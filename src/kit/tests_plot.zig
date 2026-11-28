//! `kit.plot`: a grid, a series in it, and the two numbers at its ends.
const std = @import("std");
const testing = std.testing;
const ui = @import("../ui/ui.zig");
const kit = @import("kit.zig");

const values = [_]f32{ 0.2, 0.7, 0.4, 0.9 };

const App = struct {
    height: f32 = 120,
    kind: kit.PlotKind = .line,

    fn view(a: *@This(), c: *ui.Context) void {
        kit.plot(c, &.{.{ .values = &values, .kind = a.kind }}, .{ .height = a.height });
    }
};

fn setup(a: *App, t: *ui.Tester) !void {
    a.* = .{};
    try t.init(testing.allocator, .init(a, App.view), .{ .width = 300, .height = 200 });
    t.settle(2);
}

test "a plot is a grid the series is drawn in, its ends numbered" {
    var a: App = undefined;
    var t: ui.Tester = undefined;
    try setup(&a, &t);
    defer t.deinit();

    // The two ends of the range, over the marks.
    try testing.expect(t.hasText("0.90"));
    try testing.expect(t.hasText("0.20"));

    var path_buf: [256]u8 = undefined;
    try t.screenshot(try @import("../temp_path.zig").tempPath(&path_buf, "nanoui-plot.png"));
    // The marks are a canvas leaf, laid out with room to draw in.
    var found = false;
    for (t.ctx.nodes.items) |n| switch (n.content) {
        .canvas => |cv| {
            found = true;
            try testing.expect(cv.size.w > 100);
            try testing.expect(cv.size.h > 100);
            try testing.expect(cv.shapes.items.len > 4);
        },
        else => {},
    };
    try testing.expect(found);
}

test "bars and dots are marks of their own" {
    var a: App = undefined;
    var t: ui.Tester = undefined;
    a.kind = .bars;
    try setup(&a, &t);
    defer t.deinit();
    var marks: usize = 0;
    for (t.ctx.nodes.items) |n| switch (n.content) {
        .canvas => |cv| marks = cv.shapes.items.len,
        else => {},
    };
    // Five grid lines, and a bar for each value but the lowest: its bar is
    // the floor itself, and has no height to draw.
    try testing.expectEqual(@as(usize, 8), marks);

    a.kind = .dot;
    t.settle(1);
    var dots: usize = 0;
    for (t.ctx.nodes.items) |n| switch (n.content) {
        .canvas => |cv| dots = cv.shapes.items.len,
        else => {},
    };
    // Five grid lines and four dots, all of them with room.
    try testing.expectEqual(@as(usize, 9), dots);
}
