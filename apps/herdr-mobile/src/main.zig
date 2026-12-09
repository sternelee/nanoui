//! herdr-mobile: your coding agents, on the machines that hold your code,
//! on the phone in your hand. The board is the app; Machines and Settings are
//! pages pushed from it; a session is one agent's conversation.
const std = @import("std");
const nanoui = @import("nanoui");
const ui = nanoui.ui;
const theme = @import("theme.zig");
const state = @import("state.zig");
const kit = @import("kit.zig");
const board = @import("board.zig");
const machines = @import("machines.zig");
const settings = @import("settings.zig");
const session = @import("session.zig");
const sheets = @import("sheets.zig");
const shell = @import("shell.zig");

pub fn main(init: std.process.Init) !void {
    var s: state.State = .{};
    defer s.deinit();
    // The connect sheet offers this phone's own login first, and this
    // machine's host answers from the frame the app opens with.
    s.takeUser(init.minimal.environ, init.arena.allocator());
    s.startLocal();

    const window_size = sizeFrom(init.minimal.environ, init.arena.allocator());
    const app = try nanoui.App.create(init, .{ .name = "herdr" });
    defer app.destroy();

    _ = try app.newWindow(.{
        .title = "herdr",
        // A window wide enough for the desktop frame; `HERDR_WINDOW=390x844`
        // opens the phone's own, which is also how the tests see both.
        .width = window_size.w,
        .height = window_size.h,
        .min_width = 360,
        .min_height = 600,
        .theme = theme.theme,
        .content = .{ .view = .init(&s, view) },
    });
    try app.run();
}

/// The window's size in points: 1080×760, or `HERDR_WINDOW=390x844`.
fn sizeFrom(environ: std.process.Environ, gpa: std.mem.Allocator) struct { w: f32, h: f32 } {
    const text = std.process.Environ.getAlloc(environ, gpa, "HERDR_WINDOW") catch return .{ .w = 1080, .h = 760 };
    defer gpa.free(text);
    var it = std.mem.splitScalar(u8, text, 'x');
    const w = std.fmt.parseFloat(f32, it.next() orelse "") catch 1080;
    const h = std.fmt.parseFloat(f32, it.next() orelse "") catch 760;
    return .{ .w = w, .h = h };
}

/// One view for every screen: the phone keeps one page at a time, and the
/// sheets, the toast and the clock are the frame's, so they are set here.
pub fn view(s: *state.State, c: *ui.Context) void {
    s.now = c.time;
    s.reduce_motion = c.reduced_motion;
    c.theme_chosen = theme.theme;
    // A worker that finishes asks for this frame through it.
    s.link.setContext(c);
    s.local.setContext(c);

    shell.view(s, c);

    kit.toast(c, s);
    sheets.view(s, c);
}

test {
    _ = @import("theme.zig");
    _ = @import("model.zig");
    _ = @import("state.zig");
    _ = @import("kit.zig");
    _ = @import("board.zig");
    _ = @import("machines.zig");
    _ = @import("settings.zig");
    _ = @import("session.zig");
    _ = @import("sheets.zig");
    _ = @import("shell.zig");
    _ = @import("live.zig");
    _ = @import("net/host_wire.zig");
    _ = @import("net/host_client.zig");
}
