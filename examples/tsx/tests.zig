//! The TSX compiler's output, checked the way a reader would: the same
//! screen written by hand in Zig, in a `Tester` beside it — the same boxes,
//! the same text, and the same presses, typing and toggles moving the same
//! state. The state's memory is checked too: the Tester's allocator reports
//! a leak.
const std = @import("std");
const ui = @import("nanoui").ui;
const kit = @import("nanoui").kit;
const testing = std.testing;
const generated = @import("generated.zig");
const compiler = @import("tsx");

/// `App.tsx` as Zig, by hand: the same screen, with the list kept the way a
/// Zig app keeps one, an `ArrayList` in the state's allocator.
const Handwritten = struct {
    gpa: std.mem.Allocator,
    /// The app's toasts, as `State.toasts` is in the generated view.
    toasts: kit.toast.Toaster = .{ .gpa = undefined },
    tasks: std.ArrayList(Task) = .empty,
    next_id: i32 = 1,
    draft: ui.TextBuffer = .{},
    show_done: bool = true,
    filter: Filter = .all,
    selected: []const u8 = "",
    priority: Priority = .normal,
    estimate: f64 = 15,
    owner: []const u8 = "Ada",
    /// What a press opens: the dialog that clears the board, the summary
    /// under it, and the sheet a task's detail shows in.
    confirm: bool = false,
    summary: bool = true,
    detail: bool = false,

    const Task = struct { id: i32, title: []const u8, done: bool, priority: Priority, estimate: f64, owner: []const u8 };
    /// `type Filter = "all" | "open" | "done"` in the TSX.
    const Filter = enum { all, open, done };
    /// `type Priority = "low" | "normal" | "high"`.
    const Priority = enum { low, normal, high };

    /// A state with its own allocator in it, as `State.init` makes one.
    fn init(gpa: std.mem.Allocator) Handwritten {
        var s: Handwritten = .{ .gpa = gpa };
        s.toasts.gpa = gpa;
        return s;
    }

    fn deinit(s: *Handwritten) void {
        for (s.tasks.items) |t| {
            s.gpa.free(t.title);
            s.gpa.free(t.owner);
        }
        s.tasks.deinit(s.gpa);
        s.draft.deinit();
        s.toasts.deinit();
    }

    fn add(s: *Handwritten) !void {
        const title = try s.gpa.dupe(u8, s.draft.text());
        const owner = try s.gpa.dupe(u8, s.owner);
        try s.tasks.append(s.gpa, .{ .id = s.next_id, .title = title, .done = false, .priority = s.priority, .estimate = s.estimate, .owner = owner });
        s.next_id += 1;
        s.toasts.push(.{ .title = "Added", .message = "The task is on the board.", .status = .success });
        s.draft.set("");
    }

    fn clear(s: *Handwritten) void {
        for (s.tasks.items) |t| {
            s.gpa.free(t.title);
            s.gpa.free(t.owner);
        }
        s.tasks.clearRetainingCapacity();
        s.selected = "";
        s.detail = false;
        s.toasts.push(.{ .title = "Cleared", .message = "Every task is gone.", .status = .warning });
    }

    fn view(s: *Handwritten, c: *ui.Context) void {
        // A count by hand: the same while loop the TSX writes.
        var open_count: i32 = 0;
        var n: usize = 0;
        while (n < s.tasks.items.len) : (n += 1) {
            if (!s.tasks.items[n].done) open_count += 1;
        }

        // The filter's choice, as the index `kit.select` edits.
        var filter_at: ?usize = null;
        for ([_][]const u8{ "all", "open", "done" }, 0..) |o, at| {
            if (std.mem.eql(u8, @tagName(s.filter), o)) {
                filter_at = at;
                break;
            }
        }
        // And the owner's: a string, matched against the names it offers.
        var owner_at: ?usize = null;
        for ([_][]const u8{ "Ada", "Bob", "Cy" }, 0..) |o, at| {
            if (std.mem.eql(u8, s.owner, o)) {
                owner_at = at;
                break;
            }
        }

        const root = ui.div(c).column().wFull().hFull().itemsStretch().gap(8).p(16).bg(ui.Color.hex(0xf9fafb));
        defer root.end();

        const bar = ui.div(c).row().wFull().itemsCenter().gap(8).px(16).py(12).bg(.white).border(ui.Color.hex(0xe5e7eb));
        defer bar.end();
        _ = ui.image(c, .{ .key = "./assets/nanoui.png", .bytes = @embedFile("./assets/nanoui.png"), .box = .{ .w = 20, .h = 20 }, .radius = 6 });
        ui.text(c, "Tasks", .{ .size = 18, .weight = .semibold, .color = ui.Color.hex(0x111827) });
        ui.spacer(c);
        kit.avatarGroup(c, &.{ "Ada", "Bob", "Cy", "Dee" }, .{ .size = 22, .max = 3 });
        const tip = ui.div(c).row();
        const over = tip.interaction();
        if (ui.button(c, "Clear all", .{ .variant = .ghost }).clicked) s.confirm = true;
        tip.end();
        kit.tooltip(c, over, "Remove every task", .{ .placement = .bottom, .delay = 0.35 });
        _ = ui.badge(c, c.print("{d} left", .{open_count}), ui.Color.hex(0x2563eb));

        const entry = ui.div(c).row().itemsCenter().gap(8);
        defer entry.end();
        if (ui.textField(c, &s.draft, .{ .placeholder = "New task", .width = .{ .px = 150 } }).submitted and s.draft.text().len > 0) s.add() catch {};
        if (ui.button(c, "Add", .{ .variant = .primary }).clicked and s.draft.text().len > 0) s.add() catch {};
        ui.spacer(c);
        var priority_at: usize = @backingInt(s.priority);
        if (kit.radioGroup(c, &.{ "low", "normal", "high" }, &priority_at, .{ .horizontal = true })) s.priority = @fromBackingInt(@intCast(priority_at));
        _ = kit.numberInput(c, &s.estimate, .{ .min = 5, .max = 120, .step = 5, .width = 90 });

        const filters = ui.div(c).row().itemsCenter().gap(8);
        defer filters.end();
        if (kit.select(c, "tsx_select_0", &.{ "all", "open", "done" }, &filter_at, .{ .width = 130 })) {
            if (filter_at) |at| s.filter = @fromBackingInt(@intCast(at));
        }
        const owners = [_][]const u8{ "Ada", "Bob", "Cy" };
        if (kit.select(c, "tsx_select_1", &owners, &owner_at, .{ .width = 90 })) {
            if (owner_at) |at| s.owner = owners[at];
        }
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
                if (s.filter == .done and !t.done) continue;
                if (!s.show_done and t.done) continue;
                ui.keyInt(c, @intCast(t.id));
                const row = ui.div(c).row().wFull().itemsCenter().gap(12).px(12).py(8).bg(.white).rounded(12);
                defer row.end();
                if (ui.button(c, if (t.done) "Undo" else "Done", .{ .variant = .ghost }).clicked) s.tasks.items[i].done = !t.done;
                if (ui.button(c, t.title, .{ .variant = .ghost }).clicked) {
                    s.selected = t.title;
                    s.detail = true;
                }
                _ = kit.avatar(c, .{ .name = t.owner, .size = 20 });
                ui.spacer(c);
                ui.text(c, @tagName(t.priority), .{ .size = 12, .color = ui.Color.hex(0x9ca3af) });
                ui.text(c, c.print("{} min", .{t.estimate}), .{ .size = 12, .color = ui.Color.hex(0x9ca3af) });
                ui.text(c, if (t.done) "done" else "open", .{ .size = 12, .color = ui.Color.hex(0x9ca3af) });
                if (ui.button(c, "Remove", .{ .variant = .ghost }).clicked) {
                    s.gpa.free(t.title);
                    _ = s.tasks.orderedRemove(i);
                    break;
                }
            }
        }

        ui.divider(c);
        if (kit.collapsible(c, "tsx_collapsible_0", "Summary", &s.summary)) |sec| {
            defer sec.end();
            ui.text(c, c.print("{d} tasks", .{s.tasks.items.len}), .{ .size = 12, .color = ui.Color.hex(0x9ca3af), .mono = true });
            ui.text(c, if (s.selected.len == 0) "none selected" else s.selected, .{ .size = 12, .color = ui.Color.hex(0x6b7280) });
        }
        if (kit.dialog(c, "tsx_dialog_0", &s.confirm, .{ .title = "Clear all tasks?", .description = "This cannot be undone.", .ok = "Clear", .cancel = "Keep", .ok_variant = .danger, .overlay_closable = true, .close_button = true })) |dlg| {
            ui.text(c, c.print("{d} tasks will be removed.", .{s.tasks.items.len}), .{ .size = 14, .color = ui.Color.hex(0x6b7280) });
            switch (dlg.end()) {
                .ok => s.clear(),
                .cancel => s.confirm = false,
                .none => {},
            }
        }
        if (kit.sheet(c, "tsx_sheet_0", &s.detail, .{ .side = .right, .size = 280, .title = "Task" })) |panel| {
            defer panel.end();
            ui.text(c, s.selected, .{ .size = 16, .weight = .semibold, .color = ui.Color.hex(0x111827) });
            ui.text(c, "Opened from its row: the same title, in the panel.", .{ .size = 12, .color = ui.Color.hex(0x6b7280) });
            if (ui.button(c, "Close", .{ .variant = .ghost }).clicked) s.detail = false;
        }
        // The stack is drawn last in the frame: it is over everything else.
        s.toasts.view(c);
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
    // The view and the file it imports are two units: both are compiled, and
    // each is compared with the Zig checked in beside it.
    const io = std.Io.Threaded.global_single_threaded.io();
    const unit = compiler.compileUnit(&x, @embedFile("App.tsx"), "App.tsx", .{ .dir = "examples/tsx", .io = io }) catch {
        std.debug.print("compile failed at line {d}: {s}\n", .{ x.line, x.msg });
        return error.CompileFailed;
    };
    const a = arena.allocator();
    try testing.expectEqualStrings(try tokens(a, @embedFile("generated.zig")), try tokens(a, unit.code));
    try testing.expectEqual(@as(usize, 1), unit.parts.len);
    const board = try compiler.compileWhere(&x, @embedFile("Board.tsx"), "Board.tsx", .{ .dir = "examples/tsx", .io = io, .parts = true });
    try testing.expectEqualStrings(try tokens(a, @embedFile("Board.zig")), try tokens(a, board));
}

/// Clicks the middle of the icon named `name`: the number input's `minus`
/// and `plus` say nothing else.
fn clickIcon(t: *ui.Tester, name: []const u8) !void {
    for (t.ctx.nodes.items) |n| switch (n.content) {
        .icon => |ic| if (std.mem.eql(u8, ic.name, name)) {
            t.click(n.rect.x + n.rect.w / 2, n.rect.y + n.rect.h / 2);
            return;
        },
        else => {},
    };
    return error.IconNotFound;
}

/// Clicks the middle of the last text `s` in the frame: a list opened over
/// the page is drawn after it, so its options come last.
fn clickLast(t: *ui.Tester, s: []const u8) void {
    var found: ?ui.Rect = null;
    for (t.ctx.nodes.items) |n| switch (n.content) {
        .text => |tx| if (std.mem.eql(u8, tx.str, s)) {
            found = n.rect;
        },
        else => {},
    };
    if (found) |r| t.click(r.x + r.w / 2, r.y + r.h / 2);
}

/// How many texts in the frame say exactly `s`: an avatar's initials are a
/// letter or two that nothing else on the screen spells.
fn countText(t: *ui.Tester, s: []const u8) usize {
    var n: usize = 0;
    for (t.ctx.nodes.items) |node| switch (node.content) {
        .text => |tx| if (std.mem.eql(u8, tx.str, s)) {
            n += 1;
        },
        else => {},
    };
    return n;
}

test "the generated screen is the handwritten one" {
    var g = generated.State.init(testing.allocator);
    defer g.deinit();
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&g, generated.view), .{ .width = 560, .height = 420 });
    defer t.deinit();

    var h: Handwritten = .init(testing.allocator);
    defer h.deinit();
    var th: ui.Tester = undefined;
    try th.init(testing.allocator, .init(&h, Handwritten.view), .{ .width = 560, .height = 420 });
    defer th.deinit();

    try testing.expectEqual(th.ctx.nodes.items.len, t.ctx.nodes.items.len);
    for ([_][]const u8{ "Tasks", "0 left", "New task", "Add", "low", "normal", "high", "15", "all", "Ada", "Show done", "No tasks yet", "0 tasks", "none selected", "A", "B", "C", "+1" }) |text| {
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

test "a callback with a value: picking a row out of the list" {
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
}

test "the pickers: a dropdown filter, a radio priority, and the estimate's plus" {
    var g = generated.State.init(testing.allocator);
    defer g.deinit();
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&g, generated.view), .{ .width = 560, .height = 420 });
    defer t.deinit();

    // The number input edits the estimate through the state's own field,
    // a step at a time, within its bounds.
    try testing.expectEqual(@as(f64, 15), g.estimate);
    try clickIcon(&t, "plus");
    t.settle(1);
    try testing.expectEqual(@as(f64, 20), g.estimate);
    try clickIcon(&t, "minus");
    t.settle(1);
    try testing.expectEqual(@as(f64, 15), g.estimate);

    // A radio: the priority the next task is given.
    try t.clickText("high");
    try testing.expectEqual(generated.Priority.high, g.priority);

    // The filter is a dropdown. Its button shows the choice it holds; the
    // list opens under it, and "open" is drawn only while it is open.
    try testing.expect(!t.hasText("open"));
    try t.clickText("all");
    t.settle(1);
    try testing.expect(t.hasText("open") and t.hasText("done"));
    clickLast(&t, "done");
    t.settle(1);
    try testing.expectEqual(generated.Filter.done, g.filter);
    try t.clickText("done");
    t.settle(1);
    clickLast(&t, "all");
    t.settle(1);
    try testing.expectEqual(generated.Filter.all, g.filter);

    // The task keeps what the two pickers held when it was added.
    try t.clickText("New task");
    t.typeText("Buy milk");
    t.key(.enter);
    try testing.expectEqual(@as(usize, 1), g.tasks.len);
    try testing.expectEqual(generated.Priority.high, g.tasks[0].priority);
    try testing.expectEqual(@as(f64, 15), g.tasks[0].estimate);
    try testing.expect(t.hasText("high"));
    try testing.expect(t.hasText("15 min"));

    // A done task is what "done" shows and what "open" hides.
    try t.clickText("Done"); // the row's own button
    try testing.expect(g.tasks[0].done);
    try testing.expect(t.hasText("Undo"));
    try t.clickText("all"); // the dropdown's button, showing the choice it holds
    t.settle(1);
    clickLast(&t, "open");
    t.settle(1);
    try testing.expectEqual(generated.Filter.open, g.filter);
    try testing.expect(!t.hasText("Buy milk"));
    try t.clickText("open");
    t.settle(1);
    clickLast(&t, "done");
    t.settle(1);
    try testing.expectEqual(generated.Filter.done, g.filter);
    try testing.expect(t.hasText("Buy milk"));
}

test "who is on the board, and the owner a task keeps" {
    var g = generated.State.init(testing.allocator);
    defer g.deinit();
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&g, generated.view), .{ .width = 560, .height = 420 });
    defer t.deinit();

    // The toolbar's group: an initialled circle each, and "+1" for the one
    // past `max`, which is the group drawing itself.
    try testing.expect(t.hasText("+1"));
    try testing.expectEqual(@as(usize, 1), countText(&t, "B"));

    // The next task's owner is a dropdown, starting on Ada. Its list opens
    // under it, and "Bob" is drawn only while it is open.
    try testing.expectEqualStrings("Ada", g.owner);
    try t.clickText("Ada");
    t.settle(1);
    clickLast(&t, "Bob");
    t.settle(1);
    try testing.expectEqualStrings("Bob", g.owner);
    try testing.expect(t.hasText("Bob"));

    try t.clickText("New task");
    t.typeText("Buy milk");
    t.key(.enter);
    try testing.expectEqual(@as(usize, 1), g.tasks.len);
    try testing.expectEqualStrings("Buy milk", g.tasks[0].title);
    try testing.expectEqualStrings("Bob", g.tasks[0].owner);
    // The row draws its owner's initials: a second "B", beside the group's.
    try testing.expectEqual(@as(usize, 2), countText(&t, "B"));
}

test "the dialog clears the board, and a row opens its sheet" {
    var g = generated.State.init(testing.allocator);
    defer g.deinit();
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&g, generated.view), .{ .width = 560, .height = 420 });
    defer t.deinit();

    try t.clickText("New task");
    t.typeText("Buy milk");
    t.key(.enter);
    try testing.expectEqual(@as(usize, 1), g.tasks.len);

    // A row's title opens the sheet it shows in, over the page.
    try t.clickText("Buy milk");
    t.settle(4); // the sheet slides in: only then is its Close where it draws
    try testing.expect(g.detail);
    try testing.expect(t.hasText("Opened from its row: the same title, in the panel."));
    try t.clickText("Close");
    t.settle(4); // and it slides out: the page takes the pointer again after that
    try testing.expect(!g.detail);

    // Clear all asks first: the dialog names what it removes, and only its
    // own Clear empties the list.
    try t.clickText("Clear all");
    t.settle(2);
    try testing.expect(g.confirm);
    try testing.expect(t.hasText("Clear all tasks?"));
    try testing.expect(t.hasText("1 tasks will be removed."));
    try testing.expectEqual(@as(usize, 1), g.tasks.len);
    try t.clickText("Clear");
    t.settle(2);
    try testing.expectEqual(@as(usize, 0), g.tasks.len);
    try testing.expect(!g.confirm);
    try testing.expect(t.hasText("No tasks yet"));
}

test "a toast says what happened, and goes by itself" {
    var g = generated.State.init(testing.allocator);
    defer g.deinit();
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&g, generated.view), .{ .width = 560, .height = 420 });
    defer t.deinit();

    // Adding a task says so, in the words the app gave it.
    try t.clickText("New task");
    t.typeText("Buy milk");
    t.key(.enter);
    try testing.expectEqual(@as(usize, 1), g.tasks.len);
    try testing.expect(t.hasText("Added"));
    // The message is the one the app pushed, and the field is empty again.
    try testing.expect(t.hasText("The task is on the board."));
    try testing.expectEqualStrings("", g.draft.text());
    try testing.expectEqualStrings("", g.draft.text());

    // The stack is drawn in the corner it was told: the bottom right of the
    // page, not in the middle of it.
    const at = t.findText("Added") orelse return error.ToastNotFound;
    try testing.expect(at.x > 560 / 3);
    try testing.expect(at.x + at.w < 560);
    try testing.expect(at.y > 420 / 2);

    // Four seconds by: it closes itself, and the words it held are freed.
    t.advance(5);
    try testing.expect(!t.hasText("Added"));

    // The dialog's Clear says so too, with the status it was given.
    try t.clickText("Clear all");
    t.settle(2);
    try t.clickText("Clear");
    t.settle(2);
    try testing.expectEqual(@as(usize, 0), g.tasks.len);
    try testing.expect(t.hasText("Cleared"));
    try testing.expect(t.hasText("Every task is gone."));
}

test "a tooltip names what the pointer rests on" {
    var g = generated.State.init(testing.allocator);
    defer g.deinit();
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&g, generated.view), .{ .width = 560, .height = 420 });
    defer t.deinit();

    // Nothing until the pointer has rested on the button for the delay.
    try testing.expect(!t.hasText("Remove every task"));
    try t.hoverText("Clear all");
    t.settle(60);
    try testing.expect(t.hasText("Remove every task"));

    // Away, and the label goes.
    t.moveTo(400, 300);
    t.settle(60);
    try testing.expect(!t.hasText("Remove every task"));
}
