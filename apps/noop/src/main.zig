//! This app's window on the screen: the island in the menu bar's row, as
//! tall as the notch and as wide as what it has to say.
const std = @import("std");
const nanoui = @import("nanoui");
const app_state = @import("app_state.zig");
const view = @import("view.zig");
const settings_view = @import("settings_view.zig");
const cmd = @import("cmd.zig");
const island = @import("island.zig");

pub fn main(init: std.process.Init) !void {
    // Children (`gh`, the agents) inherit this environment; without it they
    // start with none at all: no PATH, no HOME, no `~/.config/gh`.
    cmd.environ = init.minimal.environ;
    const app = try nanoui.App.create(init, .{
        .name = "noop",
        // A menu bar app: no Dock icon, no menus of its own.
        .activation = .accessory,
        // The island closing is not the app quitting; ⌘Q is.
        .quit_on_last_window_closed = false,
    });
    defer app.destroy();
    var state = app_state.State.init(init.gpa, init.io, app);
    defer state.deinit();
    state.opener = settings_view.open;
    // The island's geometry comes from the screen it lives on: the real
    // camera cutout where there is one, a small bar on the menu bar's row
    // where there is not. Both windows are placed from the same centre.
    state.geom = if (app_state.islandScreen()) |scr| island.geometry(
        @floatCast(scr.frame.x),
        @floatCast(scr.frame.width),
        @floatCast(scr.frame.y),
        @floatCast(scr.menuBarHeight()),
        if (scr.notch) |n| .{
            .x = @floatCast(n.x),
            .width = @floatCast(n.width),
            .height = @floatCast(n.height),
        } else null,
    ) else island.geometry(0, 0, 0, 0, null);
    const g = state.geom;
    state.notch = try app.newWindow(.{
        .title = "noop",
        // Born closed and closed for good where size is concerned: a
        // capsule over the notch's row, exactly as wide as what it says,
        // plus a wing's spread each side it can draw without being resized.
        // The open island is the panel window (`openPanel` below), not
        // this one grown: a resized window is a live resize whose layer
        // flashes, and a wide window here would eat the clicks of
        // everything around the notch while saying nothing.
        .width = g.capsuleW(),
        .height = g.row_h,
        .x = g.left(g.capsuleW()),
        .y = g.y,
        .resizable = false,
        .decorations = false,
        .kind = .panel,
        .non_activating = true,
        .all_spaces = true,
        .skip_taskbar = true,
        .level = .island,
        .transparent = true,
        .content = .{ .view = .init(&state, view.capsule) },
    });
    // The open island: made the first time it opens, from then on shown
    // and hidden, never resized.
    state.panel_opener = openPanel;
    state.start();
    try app.run();
}

/// The open island's window: the panel's full size, made once, on the
/// island's first open, and from then on only shown and hidden. It never
/// changes size — nothing it shows can flash — and while it is up it
/// covers the capsule window underneath, which holds the exact picture of
/// it at rest.
fn openPanel(state: *app_state.State) void {
    const g = state.geom;
    state.panel = state.app.newWindow(.{
        .title = "noop island",
        .width = g.panelWidth(),
        .height = g.open_h,
        .x = g.left(g.panelWidth()),
        .y = g.y,
        .resizable = false,
        .decorations = false,
        .kind = .panel,
        .non_activating = true,
        .all_spaces = true,
        .skip_taskbar = true,
        .level = .island,
        .transparent = true,
        .content = .{ .view = .init(state, view.view) },
    }) catch null;
}
