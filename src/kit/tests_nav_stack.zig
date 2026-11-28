//! `kit.nav_stack`: a header with the way back, and the page under it.
const std = @import("std");
const testing = std.testing;
const ui = @import("../ui/ui.zig");
const kit = @import("kit.zig");

const App = struct {
    depth: usize = 2,
    back: bool = false,

    fn view(a: *@This(), c: *ui.Context) void {
        var nav = kit.nav_stack.begin(c, .{ .title = "Message", .depth = a.depth });
        ui.text(c, "page body", .{});
        // A press pops the page, so the app remembers it.
        if (nav.back) a.back = true;
        nav.end();
    }
};

fn setup(a: *App, t: *ui.Tester, depth: usize) !void {
    a.* = .{ .depth = depth };
    try t.init(testing.allocator, .init(a, App.view), .{ .width = 400, .height = 320 });
    t.settle(2);
}

/// Clicks the middle of the icon named `name`.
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

test "a page one deep is the root: there is no way back" {
    var a: App = undefined;
    var t: ui.Tester = undefined;
    try setup(&a, &t, 1);
    defer t.deinit();
    try testing.expect(t.hasText("Message"));
    try testing.expect(t.hasText("page body"));
    // Nothing to go back to: no chevron is drawn.
    try testing.expectError(error.IconNotFound, clickIcon(&t, "chevron.left"));
}

test "a deeper page has the chevron, and a press on it goes back" {
    var a: App = undefined;
    var t: ui.Tester = undefined;
    try setup(&a, &t, 2);
    defer t.deinit();
    try clickIcon(&t, "chevron.left");
    t.settle(1);
    try testing.expect(a.back);
}

test "the title and the page are both drawn, the page under the header" {
    var a: App = undefined;
    var t: ui.Tester = undefined;
    try setup(&a, &t, 1);
    defer t.deinit();
    var title_y: f32 = -1;
    var body_y: f32 = -1;
    for (t.ctx.nodes.items) |n| switch (n.content) {
        .text => |tx| {
            if (std.mem.eql(u8, tx.str, "Message")) title_y = n.rect.y;
            if (std.mem.eql(u8, tx.str, "page body")) body_y = n.rect.y;
        },
        else => {},
    };
    try testing.expect(title_y >= 0 and body_y > title_y);
}
