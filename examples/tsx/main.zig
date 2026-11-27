//! A window of native UI whose screen is written in TSX: `App.tsx` is
//! compiled to `generated.zig` by `zig build tsx`, and this file gives it a
//! window. No JavaScript runs in the app.
const std = @import("std");
const nanoui = @import("nanoui");
const view = @import("generated.zig");

pub fn main(init: std.process.Init) !void {
    var state = view.State.init(init.gpa);
    defer state.deinit();
    const app = try nanoui.App.create(init, .{ .name = "TSX" });
    defer app.destroy();
    _ = try app.newWindow(.{
        .title = "TSX",
        .width = 560,
        .height = 420,
        .content = .{ .view = .init(&state, view.view) },
    });
    try app.run();
}
