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
    about: bool = false,
    tools: bool = false,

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
        ui.spacer(c);
        {
            const popRow = ui.div(c).row();
            const overAbout = popRow.interaction();
            if (ui.button(c, "About", .{ .variant = .ghost }).clicked) s.about = !s.about;
            popRow.end();
            if (overAbout.clicked) s.about = !s.about;
            if (kit.popover(c, "tsx_popover_0", &s.about, overAbout.rect, .{ .placement = .bottom_end, .width = 240 })) |panel| {
                defer panel.end();
                const body = ui.div(c).column().gap(4).p(4);
                defer body.end();
                ui.text(c, "Tasks", .{ .size = 14, .color = ui.Color.hex(0x111827) });
                ui.text(c, "A screen compiled from TSX to Zig.", .{ .size = 12, .color = ui.Color.hex(0x6b7280) });
                ui.text(c, "No JavaScript runs in the app.", .{ .size = 12, .color = ui.Color.hex(0x6b7280) });
            }
        }
        {
            const mnuRow = ui.div(c).row();
            const overTools = mnuRow.interaction();
            if (ui.button(c, "More", .{ .variant = .ghost }).clicked) s.tools = !s.tools;
            mnuRow.end();
            if (overTools.clicked) s.tools = !s.tools;
            const items = [_]kit.MenuItem{
                .{ .label = "Mark all done" },
                .{ .label = "Undo all" },
                .{ .separator = true },
                .{ .label = "Clear all", .danger = true },
            };
            if (kit.menu(c, "tsx_menu_0", &s.tools, overTools.rect, &items, .{ .placement = .bottom_end, .width = 190 })) |at| {
                switch (at) {
                    0 => for (s.tasks.items) |*t| {
                        t.done = true;
                    },
                    1 => for (s.tasks.items) |*t| {
                        t.done = false;
                    },
                    3 => s.confirm = true,
                    else => {},
                }
            }
        }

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

test {
    // The presses and toggles, which need only the generated view.
    _ = @import("tests_app.zig");
    // Every element once, on one screen: the smoke test.
    _ = @import("tests_smoke.zig");
}
