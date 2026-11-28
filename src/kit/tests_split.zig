//! `kit.split`: two columns while there is room, one when there is not.
const std = @import("std");
const testing = std.testing;
const ui = @import("../ui/ui.zig");
const kit = @import("kit.zig");

const App = struct {
    fn view(_: *@This(), c: *ui.Context) void {
        var s = kit.split.begin(c, .{ .width = 180, .breakpoint = 620 });
        if (s.wide) ui.text(c, "sidebar", .{});
        kit.split.middle(&s);
        ui.text(c, "content", .{});
        s.end();
    }
};

fn shot(a: *App, t: *ui.Tester, width: f32) !void {
    try t.init(testing.allocator, .init(a, App.view), .{ .width = width, .height = 300 });
    t.settle(2);
}

test "a wide window shows the sidebar and the content beside it" {
    var a: App = .{};
    var t: ui.Tester = undefined;
    try shot(&a, &t, 800);
    defer t.deinit();
    try testing.expect(t.hasText("sidebar"));
    try testing.expect(t.hasText("content"));
    // The content starts after the sidebar and the band beside it.
    var side_x: f32 = -1;
    var main_x: f32 = -1;
    for (t.ctx.nodes.items) |n| switch (n.content) {
        .text => |tx| {
            if (std.mem.eql(u8, tx.str, "sidebar")) side_x = n.rect.x;
            if (std.mem.eql(u8, tx.str, "content")) main_x = n.rect.x;
        },
        else => {},
    };
    try testing.expect(side_x >= 0 and main_x > side_x + 100);
}

test "a narrow one drops the sidebar, and needs no state of its own" {
    var a: App = .{};
    var t: ui.Tester = undefined;
    try shot(&a, &t, 400);
    defer t.deinit();
    try testing.expect(!t.hasText("sidebar"));
    try testing.expect(t.hasText("content"));
}
