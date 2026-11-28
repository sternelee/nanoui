//! The example's own tests: what the generated view does when it is typed
//! into, toggled, pressed and read back — a Tester over `generated.zig`.
const std = @import("std");
const ui = @import("nanoui").ui;
const testing = std.testing;
const generated = @import("generated.zig");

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

test "a menu acts on every task, and a popover explains the screen" {
    var g = generated.State.init(testing.allocator);
    defer g.deinit();
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&g, generated.view), .{ .width = 560, .height = 420 });
    defer t.deinit();

    try t.clickText("New task");
    t.typeText("Buy milk");
    t.key(.enter);
    try testing.expectEqual(@as(usize, 1), g.tasks.len);

    // The trigger opens the menu over it; an item runs and shuts it again.
    try t.clickText("More");
    t.settle(4);
    try testing.expect(t.hasText("Mark all done"));
    try t.clickText("Mark all done");
    t.settle(4);
    try testing.expect(g.tasks[0].done);
    try testing.expect(!t.hasText("Mark all done"));

    // And the popover's content is the element its prop holds.
    try t.clickText("About");
    t.settle(4);
    try testing.expect(t.hasText("No JavaScript runs in the app."));
    try t.clickText("About");
    t.settle(4);
    try testing.expect(!t.hasText("No JavaScript runs in the app."));
}
