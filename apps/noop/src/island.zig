//! The island's geometry and its open/closed intent, apart from the app's
//! model. Two things live here: where the island sits on a screen (a real
//! camera cutout when there is one, a small bar when there is not), and a
//! pure state machine for hover, hold and auto-close. Both are tested
//! without a screen.
const std = @import("std");

/// The island's shape on one screen, in points from that screen's top left.
/// `closed_w` is the capsule at rest; `row_h` the menu bar's row it sits in;
/// `open_h` the panel's full height; `x` centres both windows on the notch
/// (or on the screen when there is no notch).
pub const Geometry = struct {
    closed_w: f32,
    row_h: f32,
    open_h: f32,
    x: f32,
    y: f32,
    panel_w: f32,
    /// Room for the concave wings each side of the capsule at rest.
    wing: f32 = 16,
    has_notch: bool,

    /// The capsule window's width: the island plus a wing's spread each side.
    pub fn capsuleW(g: Geometry) f32 {
        // No cutout, no wings: the bar is the whole window, and a window
        // wider than what it paints is a strip that takes no clicks.
        return if (g.has_notch) g.closed_w + 2 * g.wing else g.closed_w;
    }

    /// The open panel window's width: the open island plus the wings.
    pub fn panelWidth(g: Geometry) f32 {
        return if (g.has_notch) g.panel_w + 2 * g.wing else g.panel_w;
    }

    /// Left edge of a window of width `w`, centred on the island's centre.
    pub fn left(g: Geometry, w: f32) f32 {
        return g.x + (g.closed_w - w) / 2;
    }
};

/// Widths the island grows to, shared with the view. Kept here so the
/// geometry and the drawing agree on one number.
pub const open_width: f32 = 460;
/// Height of the open panel below the resting row: a header and four rows.
pub const open_extra: f32 = 214;
/// A small bar's size on a screen without a camera cutout.
pub const bar_w: f32 = 180;
pub const bar_h: f32 = 24;
/// A notch's width when the OS does not report one (older macOS).
pub const fallback_notch_w: f32 = 184;

/// Build the geometry from a screen's frame, notch and menu bar height.
/// Pure: the caller reads `nanoui.screens.Screen` and passes the numbers in.
pub fn geometry(
    screen_x: f32,
    screen_w: f32,
    screen_y: f32,
    menu_h: f32,
    notch: ?struct { x: f32, width: f32, height: f32 },
) Geometry {
    const row = @max(bar_h, menu_h);
    if (notch) |n| {
        const cw: f32 = @max(fallback_notch_w, n.width);
        return .{
            .closed_w = cw,
            .row_h = @max(row, n.height),
            .open_h = @max(row, n.height) + open_extra,
            .x = n.x + (n.width - cw) / 2,
            .y = screen_y,
            .panel_w = @max(open_width, cw),
            .has_notch = true,
        };
    }
    return .{
        .closed_w = bar_w,
        .row_h = row,
        .open_h = row + open_extra,
        .x = screen_x + (screen_w - bar_w) / 2,
        .y = screen_y,
        .panel_w = open_width,
        .has_notch = false,
    };
}

/// One shape driven by one progress value, coucou's `IslandShape` reduced
/// to what nanoui can draw: the concave ears at the top shrink to nothing
/// as the island opens, while the bottom corners grow to the expanded
/// radius. `view` draws the three pieces from these numbers, so they move
/// together instead of each animating on its own clock.
pub const Shape = struct {
    /// 0 closed, 1 open, between while the springs move.
    pub fn progress(iw: f32, closed_w: f32, open_w: f32) f32 {
        if (open_w <= closed_w) return if (iw >= open_w) 1 else 0;
        return std.math.clamp((iw - closed_w) / (open_w - closed_w), 0, 1);
    }

    /// Radius of the two concave ears cut from the top edge. Full when
    /// closed, gone when open. `ui.hole` takes a non-negative radius.
    pub fn ear(ear_max: f32, t: f32) f32 {
        return ear_max * (1 - t);
    }

    /// Radius of the bottom corners: the notch's own when closed, the
    /// expanded corner when open.
    pub fn bottom(closed_r: f32, open_r: f32, t: f32) f32 {
        return closed_r + (open_r - closed_r) * t;
    }
};

/// The open/closed intent. coucou's lesson: "is it open" is not one boolean.
/// A hover opens it, but a pointer brushing the edge must not flash it; a
/// decision waiting on the owner holds it open; a click turns a hover-opened
/// island into a normal one that may close again. Timers are kept as epoch
/// milliseconds and checked on each frame, so no timer ever outlives a state.
pub const Open = struct {
    pub const State = enum { closed, opening, open, closing };

    state: State = .closed,
    /// The pointer is on either of the island's two windows.
    hover: bool = false,
    /// Something that needs the owner: a run, or a question waiting.
    held: bool = false,
    /// Opened by a hover, until the owner clicks inside.
    by_hover: bool = false,
    /// When a hover-close or a normal auto-close is due (epoch ms, 0 = none).
    due: u64 = 0,

    /// Grace period after the pointer leaves a hover-opened island.
    pub const hover_ms: u64 = 600;
    /// How long a normally opened island stays up after the pointer leaves.
    pub const idle_ms: u64 = 15_000;

    /// Whether the island should be expanded right now.
    pub fn expanded(self: Open) bool {
        return self.state == .opening or self.state == .open;
    }

    /// Whether the panel window may leave the screen: closed and settled.
    pub fn mayHide(self: Open) bool {
        return self.state == .closed;
    }

    /// Recompute the intent for this frame. `now` is epoch milliseconds.
    /// Returns true when the state changed, so the caller can redraw.
    pub fn tick(self: *Open, now: u64) bool {
        const before = self.state;
        const wants = self.hover or self.held;
        switch (self.state) {
            .closed, .closing => if (wants) {
                self.state = .opening;
                self.by_hover = self.hover and !self.held;
                self.due = 0;
            },
            .opening, .open => if (!wants) {
                if (self.due == 0) {
                    self.due = now + if (self.by_hover) hover_ms else idle_ms;
                } else if (now >= self.due) {
                    self.state = .closing;
                    self.by_hover = false;
                    self.due = 0;
                }
            } else {
                self.due = 0;
            },
        }
        return before != self.state;
    }

    /// The springs have settled: an opening is now open, a closing is closed.
    pub fn settled(self: *Open) void {
        switch (self.state) {
            .opening => self.state = .open,
            .closing => self.state = .closed,
            else => {},
        }
    }

    /// The owner clicked inside: a hover-opened island now follows the
    /// normal idle timer instead of folding the moment the pointer leaves.
    pub fn interacted(self: *Open) void {
        self.by_hover = false;
        self.due = 0;
    }

    /// An outside event (an alert, a run) opened or held the island: cancel
    /// any pending close so it cannot fold under the owner's click.
    pub fn hold(self: *Open, yes: bool) void {
        self.held = yes;
        if (yes) self.due = 0;
    }
};

test "geometry: a real notch sets the capsule width and centre" {
    const g = geometry(0, 1512, 0, 38, .{ .x = 664, .width = 184, .height = 38 });
    try std.testing.expectEqual(@as(f32, 184), g.closed_w);
    try std.testing.expectEqual(@as(f32, 38), g.row_h);
    try std.testing.expectEqual(@as(f32, 664), g.x);
    try std.testing.expect(g.has_notch);
    // Both windows share the island's centre: the notch's middle, 756.
    const centre = g.x + g.closed_w / 2;
    try std.testing.expectEqual(@as(f32, 756), centre);
    try std.testing.expectEqual(centre, g.left(g.capsuleW()) + g.capsuleW() / 2);
    try std.testing.expectEqual(centre, g.left(g.panelWidth()) + g.panelWidth() / 2);
}

test "geometry: a narrow notch is widened to the fallback, staying centred" {
    const g = geometry(0, 1200, 0, 30, .{ .x = 580, .width = 120, .height = 30 });
    try std.testing.expectEqual(@as(f32, 184), g.closed_w);
    try std.testing.expectEqual(@as(f32, 548), g.x);
}

test "geometry: no notch gives a small bar centred on the screen" {
    const g = geometry(100, 1000, 0, 25, null);
    try std.testing.expectEqual(@as(f32, bar_w), g.closed_w);
    try std.testing.expectEqual(@as(f32, 25), g.row_h);
    try std.testing.expectEqual(@as(f32, 510), g.x);
    try std.testing.expect(!g.has_notch);
}

test "open: hover opens, leaving waits out the grace period before closing" {
    var o: Open = .{};
    o.hover = true;
    try std.testing.expect(o.tick(1000));
    try std.testing.expectEqual(Open.State.opening, o.state);
    try std.testing.expect(o.by_hover);

    o.hover = false;
    try std.testing.expect(!o.tick(1000)); // grace period starts now: due 1600
    try std.testing.expect(o.expanded());
    try std.testing.expect(!o.tick(1599)); // 599ms < 600ms
    try std.testing.expect(o.tick(1600)); // 600ms: close
    try std.testing.expectEqual(Open.State.closing, o.state);
    o.settled();
    try std.testing.expect(o.mayHide());
}

test "open: returning during the grace period cancels the close" {
    var o: Open = .{ .state = .open, .by_hover = true };
    o.hover = false;
    _ = o.tick(1000);
    o.hover = true;
    _ = o.tick(1100);
    try std.testing.expectEqual(@as(u64, 0), o.due);
    try std.testing.expect(o.expanded());
}

test "open: a held item never closes, and holds through a hover leave" {
    var o: Open = .{ .state = .open };
    o.hold(true);
    o.hover = false;
    for (0..100) |i| _ = o.tick(@intCast(1000 + i * 1000));
    try std.testing.expect(o.expanded());
    try std.testing.expectEqual(Open.State.open, o.state);
}

test "open: a click turns a hover-open into a normal one with an idle timer" {
    var o: Open = .{ .state = .open, .by_hover = true };
    o.hover = true;
    o.interacted();
    o.hover = false;
    _ = o.tick(1000);
    try std.testing.expectEqual(@as(u64, 1000 + Open.idle_ms), o.due);
    _ = o.tick(1000 + Open.idle_ms - 1);
    try std.testing.expect(o.expanded());
    try std.testing.expect(o.tick(1000 + Open.idle_ms));
}

test "open: an alert held open then released closes on the idle timer" {
    var o: Open = .{};
    o.hold(true);
    _ = o.tick(0);
    try std.testing.expect(o.expanded());
    o.hold(false);
    _ = o.tick(1000);
    try std.testing.expectEqual(@as(u64, 1000 + Open.idle_ms), o.due);
}

test "shape: progress is clamped to the closed and open widths" {
    try std.testing.expectEqual(@as(f32, 0), Shape.progress(184, 184, 460));
    try std.testing.expectEqual(@as(f32, 1), Shape.progress(460, 184, 460));
    try std.testing.expectEqual(@as(f32, 0), Shape.progress(100, 184, 460));
    try std.testing.expectEqual(@as(f32, 1), Shape.progress(999, 184, 460));
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), Shape.progress(322, 184, 460), 1e-5);
}

test "shape: ears shrink and bottom corners grow with progress" {
    try std.testing.expectApproxEqAbs(@as(f32, 16), Shape.ear(16, 0), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 0), Shape.ear(16, 1), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 8), Shape.ear(16, 0.5), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 16), Shape.bottom(16, 22, 0), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 22), Shape.bottom(16, 22, 1), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 19), Shape.bottom(16, 22, 0.5), 1e-5);
}
