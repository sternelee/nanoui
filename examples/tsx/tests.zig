//! The TSX compiler's output, checked the way a reader would: the same
//! screen written by hand in Zig, in a `Tester` beside it — the same boxes,
//! the same text, and the same presses, typing and toggles moving the same
//! state. The state's memory is checked too: the Tester's allocator reports
//! a leak.
const std = @import("std");
const ui = @import("nanoui").ui;
const testing = std.testing;
const generated = @import("generated.zig");
const compiler = @import("tsx");

/// `App.tsx` as Zig, by hand: the same screen, with the list kept the way a
/// Zig app keeps one, an `ArrayList` in the state's allocator.
const Handwritten = struct {
    gpa: std.mem.Allocator,
    tasks: std.ArrayList(Task) = .empty,
    next_id: i32 = 1,
    draft: ui.TextBuffer = .{},
    show_done: bool = true,
    filter: Filter = .all,
    selected: []const u8 = "",

    const Task = struct { id: i32, title: []const u8, done: bool };
    /// `type Filter = "all" | "open"` in the TSX.
    const Filter = enum { all, open };

    fn deinit(s: *Handwritten) void {
        for (s.tasks.items) |t| s.gpa.free(t.title);
        s.tasks.deinit(s.gpa);
        s.draft.deinit();
    }

    fn add(s: *Handwritten) !void {
        const title = try s.gpa.dupe(u8, s.draft.text());
        try s.tasks.append(s.gpa, .{ .id = s.next_id, .title = title, .done = false });
        s.next_id += 1;
        s.draft.set("");
    }

    fn clear(s: *Handwritten) void {
        for (s.tasks.items) |t| s.gpa.free(t.title);
        s.tasks.clearRetainingCapacity();
    }

    fn view(s: *Handwritten, c: *ui.Context) void {
        // A count by hand: the same while loop the TSX writes.
        var open_count: i32 = 0;
        var n: usize = 0;
        while (n < s.tasks.items.len) : (n += 1) {
            if (!s.tasks.items[n].done) open_count += 1;
        }

        const root = ui.div(c).column().wFull().hFull().itemsStretch().gap(12).p(16).bg(ui.Color.hex(0xf9fafb));
        defer root.end();

        const bar = ui.div(c).row().wFull().itemsCenter().gap(8).px(16).py(12).bg(.white).border(ui.Color.hex(0xe5e7eb));
        defer bar.end();
        _ = ui.image(c, .{ .key = "./assets/nanoui.png", .bytes = @embedFile("./assets/nanoui.png"), .box = .{ .w = 20, .h = 20 }, .radius = 6 });
        ui.text(c, "Tasks", .{ .size = 18, .weight = .semibold, .color = ui.Color.hex(0x111827) });
        ui.spacer(c);
        _ = ui.badge(c, c.print("{d} left", .{open_count}), ui.Color.hex(0x2563eb));

        const entry = ui.div(c).row().itemsCenter().gap(8);
        defer entry.end();
        if (ui.textField(c, &s.draft, .{ .placeholder = "New task", .width = .{ .px = 220 } }).submitted and s.draft.text().len > 0) s.add() catch {};
        if (ui.button(c, "Add", .{ .variant = .primary }).clicked and s.draft.text().len > 0) s.add() catch {};
        ui.spacer(c);
        var filter_sel: usize = @backingInt(s.filter);
        if (ui.segmented(c, &.{ "all", "open" }, &filter_sel)) s.filter = if (filter_sel == 1) .open else .all;
        _ = ui.checkbox(c, "Show done", &s.show_done);

        if (s.tasks.items.len == 0) {
            const empty = ui.div(c).column().wFull().itemsCenter().gap(8).py(24);
            defer empty.end();
            _ = ui.svg(c, .{ .key = "./assets/mark.svg", .bytes = @embedFile("./assets/mark.svg"), .size = 32, .color = ui.Color.hex(0xd1d5db) });
            ui.text(c, "No tasks yet", .{ .size = 14, .color = ui.Color.hex(0x6b7280) });
        } else {
            const list = ui.div(c).column().wFull().gap(8);
            defer list.end();
            var i: usize = 0;
            while (i < s.tasks.items.len) : (i += 1) {
                const t = s.tasks.items[i];
                if (s.filter == .open and t.done) continue;
                if (!s.show_done and t.done) continue;
                ui.keyInt(c, @intCast(t.id));
                const row = ui.div(c).row().wFull().itemsCenter().gap(12).px(12).py(8).bg(.white).rounded(12);
                defer row.end();
                if (ui.button(c, if (t.done) "Undo" else "Done", .{ .variant = .ghost }).clicked) s.tasks.items[i].done = !t.done;
                if (ui.button(c, t.title, .{ .variant = .ghost }).clicked) s.selected = t.title;
                ui.spacer(c);
                ui.text(c, if (t.done) "done" else "open", .{ .size = 12, .color = ui.Color.hex(0x9ca3af) });
                if (ui.button(c, "Remove", .{ .variant = .ghost }).clicked) {
                    s.gpa.free(t.title);
                    _ = s.tasks.orderedRemove(i);
                    break;
                }
            }
        }

        ui.divider(c);
        ui.text(c, c.print("{d} tasks", .{s.tasks.items.len}), .{ .size = 12, .color = ui.Color.hex(0x9ca3af), .mono = true });
        ui.text(c, if (s.selected.len == 0) "none selected" else s.selected, .{ .size = 12, .color = ui.Color.hex(0x6b7280) });
    }
};

/// The compiler's output without its layout, which `zig fmt` settles.
fn tokens(a: std.mem.Allocator, s: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (s) |c| if (c != ' ' and c != '\n' and c != '\t') try out.append(a, c);
    return out.items;
}

test "generated.zig is what the compiler makes of App.tsx" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var x: compiler.diag.Ctx = .{ .a = arena.allocator() };
    const out = compiler.compile(&x, @embedFile("App.tsx"), "App.tsx") catch {
        std.debug.print("compile failed at line {d}: {s}\n", .{ x.line, x.msg });
        return error.CompileFailed;
    };
    const a = arena.allocator();
    try testing.expectEqualStrings(try tokens(a, @embedFile("generated.zig")), try tokens(a, out));
}

test "the generated screen is the handwritten one" {
    var g = generated.State.init(testing.allocator);
    defer g.deinit();
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&g, generated.view), .{ .width = 560, .height = 420 });
    defer t.deinit();

    var h: Handwritten = .{ .gpa = testing.allocator };
    defer h.deinit();
    var th: ui.Tester = undefined;
    try th.init(testing.allocator, .init(&h, Handwritten.view), .{ .width = 560, .height = 420 });
    defer th.deinit();

    try testing.expectEqual(th.ctx.nodes.items.len, t.ctx.nodes.items.len);
    for ([_][]const u8{ "Tasks", "0 left", "New task", "Add", "all", "open", "Show done", "No tasks yet", "0 tasks", "none selected" }) |text| {
        try testing.expect(t.hasText(text));
        try testing.expect(th.hasText(text));
    }
}

test "typing in the field and pressing Return adds a task" {
    var g = generated.State.init(testing.allocator);
    defer g.deinit();
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&g, generated.view), .{ .width = 560, .height = 420 });
    defer t.deinit();

    try t.clickText("New task");
    t.typeText("Buy milk");
    try testing.expectEqualStrings("Buy milk", g.draft.text());
    t.key(.enter);
    try testing.expectEqual(@as(usize, 1), g.tasks.len);
    try testing.expectEqualStrings("Buy milk", g.tasks[0].title);
    try testing.expectEqualStrings("", g.draft.text());
    try testing.expect(t.hasText("Buy milk"));

    // The Add button reads the same draft.
    try t.clickText("New task");
    t.typeText("Walk");
    try t.clickText("Add");
    try testing.expectEqual(@as(usize, 2), g.tasks.len);
    try testing.expectEqualStrings("Walk", g.tasks[1].title);
}

test "a list: add, toggle and remove; the checkbox hides what is done" {
    var g = generated.State.init(testing.allocator);
    defer g.deinit();
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&g, generated.view), .{ .width = 560, .height = 420 });
    defer t.deinit();

    try t.clickText("New task");
    t.typeText("Task 1");
    t.key(.enter);
    try t.clickText("New task");
    t.typeText("Task 2");
    t.key(.enter);
    try testing.expectEqual(@as(usize, 2), g.tasks.len);
    try testing.expect(t.hasText("2 left"));
    try testing.expect(t.hasText("2 tasks"));

    try t.clickText("Done");
    try testing.expect(g.tasks[0].done);
    try testing.expect(!g.tasks[1].done);
    try testing.expect(t.hasText("1 left"));
    try testing.expect(t.hasText("Undo"));

    try t.clickText("Show done");
    try testing.expect(!g.show_done);
    try testing.expect(!t.hasText("Task 1"));
    try testing.expect(t.hasText("Task 2"));
    try t.clickText("Show done");
    try testing.expect(t.hasText("Task 1"));

    try t.clickText("Remove");
    try testing.expectEqual(@as(usize, 1), g.tasks.len);
    try testing.expectEqualStrings("Task 2", g.tasks[0].title);
    try testing.expect(!t.hasText("Task 1"));

    try t.clickText("Remove");
    try testing.expectEqual(@as(usize, 0), g.tasks.len);
    try testing.expect(t.hasText("No tasks yet"));
}

test "a callback with a value: picking a row, and the segmented filter" {
    var g = generated.State.init(testing.allocator);
    defer g.deinit();
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&g, generated.view), .{ .width = 560, .height = 420 });
    defer t.deinit();

    try t.clickText("New task");
    t.typeText("Buy milk");
    t.key(.enter);
    try testing.expectEqualStrings("", g.selected);

    // The row's title is a button given the task: the component calls its
    // callback with it, and the app keeps the title.
    try t.clickText("Buy milk");
    try testing.expectEqualStrings("Buy milk", g.selected);
    try testing.expect(t.hasText("Buy milk"));

    // The filter is one choice out of two, bound to the string it holds.
    try t.clickText("Done");
    try testing.expect(g.tasks[0].done);
    try t.clickText("open");
    try testing.expectEqual(generated.Filter.open, g.filter);
    try testing.expect(!t.hasText("Undo")); // the done row is not shown
    try t.clickText("all");
    try testing.expectEqual(generated.Filter.all, g.filter);
    try testing.expect(t.hasText("Undo"));
}
