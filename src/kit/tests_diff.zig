//! `kit.diff`: the lines between two texts, and the view of them.
const std = @import("std");
const testing = std.testing;
const ui = @import("../ui/ui.zig");
const kit = @import("kit.zig");

test "a changed line is a removal then an addition, the rest is context" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const rows = try kit.diff.lines(arena.allocator(), "a\nb\nc", "a\nx\nc");
    try testing.expectEqual(@as(usize, 4), rows.len);
    try testing.expectEqual(kit.diff.Kind.context, rows[0].kind);
    try testing.expectEqualStrings("a", rows[0].text);
    try testing.expectEqual(@as(usize, 1), rows[0].old_no.?);
    try testing.expectEqual(kit.diff.Kind.removed, rows[1].kind);
    try testing.expectEqualStrings("b", rows[1].text);
    try testing.expectEqual(@as(?usize, null), rows[1].new_no);
    try testing.expectEqual(kit.diff.Kind.added, rows[2].kind);
    try testing.expectEqualStrings("x", rows[2].text);
    try testing.expectEqual(@as(?usize, null), rows[2].old_no);
    try testing.expectEqual(kit.diff.Kind.context, rows[3].kind);
    const n = kit.diff.count(rows);
    try testing.expectEqual(@as(usize, 1), n.added);
    try testing.expectEqual(@as(usize, 1), n.removed);
}

test "an appended line is an addition, a dropped one a removal" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const grew = try kit.diff.lines(arena.allocator(), "a", "a\nb");
    try testing.expectEqual(@as(usize, 2), grew.len);
    try testing.expectEqual(kit.diff.Kind.added, grew[1].kind);
    try testing.expectEqual(@as(usize, 2), grew[1].new_no.?);
    const shrank = try kit.diff.lines(arena.allocator(), "a\nb", "a");
    try testing.expectEqual(kit.diff.Kind.removed, shrank[1].kind);
    try testing.expectEqual(@as(usize, 2), shrank[1].old_no.?);
    // The same text changes nothing.
    const same = try kit.diff.lines(arena.allocator(), "a\nb", "a\nb");
    try testing.expectEqual(@as(usize, 2), same.len);
    try testing.expectEqual(kit.diff.Kind.context, same[1].kind);
}

test "a text too long to compare is one block each way" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var big: std.ArrayList(u8) = .empty;
    for (0..kit.diff.max_lines + 5) |i| try big.appendSlice(a, try std.fmt.allocPrint(a, "line {d}\n", .{i}));
    const rows = try kit.diff.lines(a, big.items, "short");
    // Every line of the old, then the new's one.
    try testing.expectEqual(kit.diff.max_lines + 6, rows.len);
    try testing.expectEqual(kit.diff.Kind.removed, rows[0].kind);
    try testing.expectEqual(kit.diff.Kind.added, rows[rows.len - 1].kind);
}

test "the view draws a row a line, its numbers and its words" {
    const App = struct {
        fn view(_: *u8, c: *ui.Context) void {
            const rows = kit.diff.lines(c.alloc(), "one\ntwo", "one\nthree") catch return;
            kit.diff.view(c, rows, .{ .height = .{ .px = 120 } });
        }
    };
    var nothing: u8 = 0;
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&nothing, App.view), .{ .width = 320, .height = 200 });
    defer t.deinit();
    t.settle(2);
    // The context, the removal and the addition, each drawn.
    try testing.expect(t.hasText("one"));
    try testing.expect(t.hasText("two"));
    try testing.expect(t.hasText("three"));
    // Two numbers and the line itself, a row each: three rows, nine texts.
    var texts: usize = 0;
    for (t.ctx.nodes.items) |n| switch (n.content) {
        .text => texts += 1,
        else => {},
    };
    try testing.expectEqual(@as(usize, 9), texts);
}
