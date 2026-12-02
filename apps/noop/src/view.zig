//! The island: what is waiting on GitHub, closed to a notch's width under
//! the menu bar and open, under the pointer or with work to show, as tall as
//! what it has to say. A row per item; a clicked row runs an agent; a run's
//! card shows its steps, its question, and the way out of it.
const std = @import("std");
const nanoui = @import("nanoui");
const ui = nanoui.ui;
const types = @import("types.zig");
const agent = @import("agent.zig");
const app_state = @import("app_state.zig");
const geom_mod = @import("island.zig");

/// How many rows the open island lists before it says how many more.
const max_rows: usize = 4;
const dark: ui.Color = .hex(0x0e0e12);
const row_hover: ui.Color = .hex(0x1c1c24);
const white: ui.Color = .hex(0xf2f2f7);
const gray: ui.Color = .hex(0xb0b0ba);
const green: ui.Color = .hex(0x4ade80);
const red: ui.Color = .hex(0xf87171);
const amber: ui.Color = .hex(0xfbbf24);
const violet: ui.Color = .hex(0xa78bfa);

/// The bottom's corner radius: the notch's own, so the island reads as
/// extruded from the screen rather than laid on it. The top is square,
/// cut straight from the screen's top edge, and the wings are as deep.
const shape_r: f32 = 16;
/// The bottom corners when the island is fully open (coucou's expanded
/// corner). The closed capsule keeps the notch's own, `shape_r`.
const expanded_r: f32 = 22;

/// The two curves coucou taught us to separate: opening springs in with a
/// little life, closing folds away quickly and without a bounce.
fn openTransition() ui.motion.Transition {
    return .{ .spring = ui.motion.Spring.visual(0.5, 0.28) };
}
fn closeTransition() ui.motion.Transition {
    return .{ .tween = .{ .duration = 0.34, .ease = .{ .bezier = .{ 0.45, 0, 0.2, 1 } } } };
}

pub fn view(self: *app_state.State, c: *ui.Context) void {
    // The open island's window never changes size: the springs grow the
    // island inside its fixed canvas. A window resized while its layer
    // presents is a live resize the whole animation through — the layer's
    // last drawable is older than its bounds, and the strip it doesn't
    // cover flashes. So the panel is its own window, shown and hidden,
    // never resized; the capsule under it is another, and at rest the two
    // draw the same pixels in the same place.
    const g = self.geom;
    self.syncHeld();
    const open = self.open.expanded();
    // One frame for both of the island's sizes. `initial` is what a fresh
    // motion state starts from — the panel's first frame must be exactly
    // the capsule the capsule window is already drawing, or the handoff
    // itself is the flash. Width follows the open intent, height too.
    const f = ui.motion.frame(c, .{
        .target = .{ .width = if (open) geom_mod.open_width else g.closed_w, .height = if (open) g.open_h else g.row_h },
        .initial = .{ .width = g.closed_w, .height = g.row_h },
        // Keep the opening spring until the island is fully grown; only a
        // closing intent folds with the quick tween. At rest the curve is
        // irrelevant: retargeting to the same value starts no animation.
        .transition = if (open) openTransition() else closeTransition(),
    });
    const iw = f.width orelse g.closed_w;
    const ih = f.height orelse g.row_h;
    // Springs settle asymptotically: once both are at an end, tell the
    // intent so a closing island can finally leave the screen.
    const settled = (@abs(iw - g.closed_w) < 0.5 or @abs(iw - geom_mod.open_width) < 0.5) and
        (@abs(ih - g.row_h) < 0.5 or @abs(ih - g.open_h) < 0.5);
    if (settled) self.open.settled();
    // Feed the pointer back into the intent: the panel's hover keeps it up.
    self.hover_panel = island(self, c, iw, ih, ih > g.row_h + 8);
    self.open.hover = self.hover_capsule or self.hover_panel;
    // The intent is read after the hover it depends on, not a frame late.
    _ = self.open.tick(self.nowMs());
    // And what the island shows follows the intent as it stands now.
    if (self.open.expanded() != open) c.changed = true;
    // The island's hover is read from the pointer's position here, not from
    // a box nanoui marks hot, so a move onto or off it changes no `hot`: ask
    // for every move to draw a frame, or the island neither opens on hover
    // nor folds when the pointer leaves.
    c.wants_moves = true;
    // Last, having drawn this frame: whether the panel window should be
    // on screen at all.
    self.syncPanel();
}

/// The closed capsule's own window: the notch's row, nothing more. It
/// never changes size, so it never shows a drawable of the wrong shape,
/// and being exactly the capsule, nothing around the notch loses its
/// clicks. Its hover is what opens the panel; the panel's is what keeps
/// it open, and at rest the two draw the same pixels in the same place,
/// so the handoff in either direction is nothing to see.
pub fn capsule(self: *app_state.State, c: *ui.Context) void {
    const g = self.geom;
    self.syncHeld();
    // The same picture the panel draws at rest, pixel for pixel, whichever
    // screen this is: on a screen without a camera cutout it is a small bar
    // with a status dot, not a black rectangle pretending to be a notch.
    self.hover_capsule = island(self, c, g.closed_w, c.size.h, false);
    self.open.hover = self.hover_capsule or self.hover_panel;
    _ = self.open.tick(self.nowMs());
    c.wants_moves = true;
    self.syncPanel();
}

/// The small bar's one line, centred in whatever box is the bar: the same
/// information as the capsule, in less room. The leading icon carries the
/// state.
fn barLine(self: *app_state.State, c: *ui.Context) void {
    const shown = if (self.screen == .run) self.shownItem() else top(self);
    if (shown) |it| {
        ui.icon(c, it.kind.symbol(), .{ .size = 11, .color = color(it.state) });
        ui.text(c, it.title, .{ .size = 11, .weight = .semibold, .color = white, .truncate = .ellipsis });
    } else {
        ui.icon(c, "bell.slash", .{ .size = 11, .color = gray });
        ui.text(c, "noop", .{ .size = 11, .weight = .semibold, .color = white });
    }
}

/// The island itself, in a canvas whose middle the notch is: one shape
/// driven by a single progress value. With a notch, the top is square along
/// the screen's edge, the top corners cut into concave ears that shrink away
/// as it opens, and the bottom is a notch-round capsule whose corners grow
/// to the expanded radius. Without one, the closed island is a bar, a pill,
/// whose top corners square off and bottom corners grow as it opens. Every
/// piece reads the same `t`, so there is no seam between them mid-flight,
/// and at rest it is what the capsule window draws. Returns whether the
/// pointer is on it.
fn island(self: *app_state.State, c: *ui.Context, iw: f32, ih: f32, open: bool) bool {
    const g = self.geom;
    const t = geom_mod.Shape.progress(iw, g.closed_w, geom_mod.open_width);
    const ear_r = if (g.has_notch) geom_mod.Shape.ear(shape_r, t) else 0;
    const bar_r = @min(shape_r, g.row_h / 2);
    const top_r = if (g.has_notch) 0 else bar_r * (1 - t);
    const bottom_r = if (g.has_notch)
        geom_mod.Shape.bottom(shape_r, expanded_r, t)
    else
        bar_r + (expanded_r - bar_r) * t;
    const ix = (c.size.w - iw) / 2;
    // The wings are outside the island's box and the box clips what it
    // holds: they are drawn beside it, not in it, and each is hovered on
    // its own. As the ears shrink they fold into the body and disappear.
    const left = if (ear_r > 0.5) wing(c, ix, -1, ear_r) else false;
    const right = if (ear_r > 0.5) wing(c, ix + iw, 1, ear_r) else false;
    const box = ui.div(c).absolute().offset(ix, 0).w(iw).h(ih).clip().control();
    defer box.end();
    body(c, iw, ih, top_r, bottom_r);
    // With a notch, the panel's own content. Without one, the bar's line
    // gives way to it over the first of the opening, so the handoff from
    // the capsule window is still nothing to see.
    const k: f32 = if (g.has_notch) 1 else std.math.clamp(t / 0.3, 0, 1);
    if (k < 1) {
        const line = ui.div(c).row().itemsCenter().justifyCenter().gap(6).sizeFull().opacity(1 - k);
        defer line.end();
        barLine(self, c);
    }
    if (k > 0) {
        const bd = ui.div(c).column().px(14).pt(8).pb(10).gap(8).sizeFull().opacity(k);
        defer bd.end();
        header(self, c, open);
        if (open) {
            if (self.screen == .run) run(self, c) else list(self, c);
        }
    }
    // The silhouette itself, not a box: the wings' hover is part of the
    // island's, and what the box clips away (below the window's bottom,
    // where the springs have not reached) is not the pointer's to hit.
    return over(c, ix, 0, iw, @min(ih, c.size.h)) or left or right;
}

/// The island's body in its box, all one color: a top cap of radius `top_r`
/// (none where the top is square), a bottom cap of radius `bottom_r`, and
/// the square middle over both, hiding the rounding where they meet.
fn body(c: *ui.Context, iw: f32, ih: f32, top_r: f32, bottom_r: f32) void {
    if (top_r > 0.5)
        ui.div(c).absolute().offset(0, 0).w(iw).h(2 * top_r).rounded(top_r).bg(dark).end();
    ui.div(c).absolute().offset(0, ih - 2 * bottom_r).w(iw).h(2 * bottom_r).rounded(bottom_r).bg(dark).end();
    const mid = ih - top_r - bottom_r;
    if (mid > 0)
        ui.div(c).absolute().offset(0, top_r).w(iw).h(mid).bg(dark).end();
}

/// One wing, where the screen's top edge meets the island's side at `x`:
/// `side` −1 spreads left of the side, 1 right. The black runs along the
/// edge out past the side by `r` and the foot is cut back on a concave arc —
/// a rounded box rounds its corners inward, so the arc the other way is
/// black taken away, a hole. `r` is the live ear radius, so the wing folds
/// into the body as the island opens. Returns whether the pointer is on it.
fn wing(c: *ui.Context, x: f32, side: comptime_int, r: f32) bool {
    const w = ui.div(c).absolute().offset(if (side < 0) x - r else x, 0).w(r).h(r).bg(dark);
    w.end();
    const pocket = ui.div(c).absolute().offset(if (side < 0) x - 2 * r else x, 0).w(2 * r).h(2 * r);
    _ = ui.hole(c, if (side < 0) "wing left" else "wing right", r);
    pocket.end();
    // The wing's black is only the square the ear cuts into: outside the
    // concave arc the pointer is over the screen, not the island.
    const wx = if (side < 0) x - r else x;
    return over(c, wx, 0, r, r);
}

/// Whether the pointer is inside a rectangle of the canvas.
fn over(c: *ui.Context, x: f32, y: f32, w: f32, h: f32) bool {
    const m = c.input.mouse;
    return m.x >= x and m.y >= y and m.x < x + w and m.y < y + h;
}

/// The line across the notch: what wants attention, and what is going on.
fn header(self: *app_state.State, c: *ui.Context, open: bool) void {
    const line = ui.div(c).row().itemsCenter().gap(8).wFull().h(18);
    defer line.end();
    const shown = if (self.screen == .run) self.shownItem() else top(self);
    const n = self.waiting();
    if (shown) |it| {
        ui.icon(c, it.kind.symbol(), .{ .size = 12, .color = color(it.state) });
        ui.text(c, it.title, .{
            .size = 12,
            .weight = .semibold,
            .color = white,
            .truncate = .ellipsis,
        });
        ui.div(c).grow().end();
        if (!open and n > 0) {
            ui.textf(c, .{ .size = 11, .color = gray }, "{d} waiting", .{n});
        }
    } else {
        ui.icon(c, "bell.slash", .{ .size = 12, .color = gray });
        ui.text(c, "noop", .{ .size = 12, .weight = .semibold, .color = white });
        ui.div(c).grow().end();
        // Closed with nothing to say: how the poll went, one line.
        if (self.status.len > 0) ui.text(c, self.status, .{ .size = 11, .color = toneColor(self.tone), .truncate = .ellipsis });
    }
    // The way into the settings: a menu bar app has no menus of its own, so
    // the gear rides in the notch itself. Only while the notch is open: the
    // pointer's own hover is what opens it, and that same hover slides the
    // gear to the island's new right edge, so a gear shown while closed
    // would move out from under the click aimed at it.
    if (open) {
        const gear = ui.div(c).row().itemsCenter().justifyCenter().w(18).h(18).rounded(6).control().hover(row_hover);
        defer gear.end();
        ui.icon(c, "gearshape", .{ .size = 11, .color = gray });
        if (gear.clicked()) self.openSettings();
    }
}

/// One row per item waiting, and how many are left over.
fn list(self: *app_state.State, c: *ui.Context) void {
    var wanted: ?usize = null;
    var seen: usize = 0;
    for (self.items.items, 0..) |*it, i| {
        if (!it.state.shown()) continue;
        if (seen == max_rows) break;
        seen += 1;
        if (row(self, c, it)) wanted = i;
    }
    if (seen == 0) {
        ui.text(c, "Nothing waiting. Pull requests, issues and mentions land here.", .{
            .size = 11,
            .color = gray,
            .wrap = true,
            .max_lines = 2,
        });
    } else if (seen == max_rows and work(self) > max_rows) {
        const more = ui.div(c).row().itemsCenter().px(8).h(20).rounded(8).control().hover(row_hover);
        defer more.end();
        ui.text(c, "and more — open noop to see all", .{ .size = 11, .color = gray, .truncate = .ellipsis });
        if (more.clicked()) self.openSettings();
    }
    if (wanted) |i| self.click(i);
}

/// A row: the kind, the title, its repo and number; a click runs an agent.
fn row(self: *app_state.State, c: *ui.Context, it: *types.Item) bool {
    _ = self;
    ui.key(c, it.key);
    const d = ui.div(c).row().itemsCenter().gap(8).wFull().h(32).px(8).rounded(9).control().hover(row_hover);
    defer d.end();
    ui.icon(c, it.kind.symbol(), .{ .size = 12, .color = color(it.state) });
    ui.text(c, it.title, .{ .size = 12, .color = white, .truncate = .ellipsis });
    ui.div(c).grow().end();
    ui.textf(c, .{ .size = 10, .color = gray, .truncate = .ellipsis }, "{s}#{d}", .{ last(it.repo), it.number });
    return d.clicked();
}

/// The item's run: its steps as they land, its question when it asks one,
/// and the way to stop it.
fn run(self: *app_state.State, c: *ui.Context) void {
    const index = self.shown;
    const it = &self.items.items[index];
    var action: ?Action = null;
    defer if (action) |a| act(self, index, a);
    {
        const line = ui.div(c).row().itemsCenter().gap(6).wFull();
        defer line.end();
        ui.text(c, it.title, .{ .size = 11, .weight = .semibold, .color = white, .truncate = .ellipsis });
        ui.div(c).grow().end();
        ui.icon(c, "folder", .{ .size = 10, .color = gray });
        ui.text(c, if (self.workspace(it.repo)) |w| w.path else "no workspace — pick a folder in Settings", .{
            .size = 10,
            .color = gray,
            .truncate = .middle,
        });
    }
    if (self.runOf(it.key)) |r| {
        progress(self, c, r, &action);
    } else if (it.decision) |d| {
        decision(self, c, d, &action);
    } else {
        const tone: ui.Color = if (it.state == .failed) red else gray;
        ui.text(c, if (it.summary.len > 0) it.summary else self.status, .{
            .size = 11,
            .color = tone,
            .wrap = true,
            .max_lines = 3,
        });
    }
}

/// What the agent is doing: its steps, the newest last, and the buttons.
fn progress(self: *app_state.State, c: *ui.Context, r: *agent.Run, action: *?Action) void {
    _ = self;
    const box = ui.div(c).column().gap(3).wFull().h(96).clip();
    defer box.end();
    const steps = r.progress.steps.items;
    const from = if (steps.len > 4) steps.len - 4 else 0;
    for (steps[from..]) |s| {
        const line = ui.div(c).row().itemsCenter().gap(6).wFull();
        defer line.end();
        ui.icon(c, "circle.fill", .{ .size = 4, .color = violet });
        ui.text(c, s.text, .{ .size = 10, .color = gray, .truncate = .ellipsis });
    }
    if (r.progress.now.len > 0) {
        const line = ui.div(c).row().itemsCenter().gap(6).wFull();
        defer line.end();
        ui.icon(c, "ellipsis", .{ .size = 10, .color = amber });
        ui.text(c, r.progress.now, .{ .size = 10, .color = amber, .truncate = .ellipsis });
    }
    {
        const buttons = ui.div(c).row().itemsCenter().gap(6).wFull().h(24);
        defer buttons.end();
        if (chip(c, "Stop", .hex(0x2c2c33), white)) action.* = .stop;
        ui.div(c).grow().end();
        ui.text(c, "running", .{ .size = 10, .color = amber });
    }
}

/// The question a run asks: its options, one tap each, and the way back.
fn decision(self: *app_state.State, c: *ui.Context, d: types.Decision, action: *?Action) void {
    _ = self;
    ui.text(c, d.question, .{ .size = 11, .color = white, .wrap = true, .max_lines = 2 });
    for (d.options.items) |o| {
        ui.key(c, o.letter);
        if (chip(c, o.text, .hex(0x24242c), if (std.mem.eql(u8, o.letter, d.recommendation)) white else gray)) {
            action.* = .{ .answer = o.letter };
        }
    }
    {
        const buttons = ui.div(c).row().itemsCenter().gap(6).wFull();
        defer buttons.end();
        if (chip(c, "Later", .hex(0x1c1c24), gray)) action.* = .later;
        ui.div(c).grow().end();
        if (chip(c, "Dismiss", .hex(0x1c1c24), gray)) action.* = .dismiss;
    }
}

const Action = union(enum) {
    stop,
    later,
    dismiss,
    answer: []const u8,
};

fn act(self: *app_state.State, index: usize, a: Action) void {
    switch (a) {
        .stop => self.cancelShown(),
        .later => self.back(),
        .dismiss => self.dismiss(index),
        .answer => |letter| self.answer(index, letter),
    }
}

/// A button in the island: its label, a background, and whether it was hit.
fn chip(c: *ui.Context, label: []const u8, bg: ui.Color, fg: ui.Color) bool {
    const d = ui.div(c).row().itemsCenter().px(10).h(22).rounded(7).bg(bg).control().hover(.hex(0x2c2c36));
    defer d.end();
    ui.text(c, label, .{ .size = 10, .weight = .semibold, .color = fg, .truncate = .ellipsis });
    return d.clicked();
}

/// The first item that wants a tap: the island's face when closed.
fn top(self: *app_state.State) ?*types.Item {
    for (self.items.items) |*it| {
        if (it.state.shown()) return it;
    }
    return null;
}

/// How many items are waiting for a tap.
fn work(self: *app_state.State) usize {
    var n: usize = 0;
    for (self.items.items) |it| {
        if (it.state.shown()) n += 1;
    }
    return n;
}

fn color(state: types.State) ui.Color {
    return switch (state) {
        .waiting => violet,
        .running => amber,
        .needs_decision => amber,
        .done => green,
        .failed => red,
        .dismissed => gray,
    };
}

fn toneColor(tone: app_state.Tone) ui.Color {
    return switch (tone) {
        .quiet => gray,
        .busy => amber,
        .worry => red,
    };
}

/// The repo's name, not its owner's: "nanoui" from "sternelee/nanoui".
fn last(repo: []const u8) []const u8 {
    if (std.mem.lastIndexOfScalar(u8, repo, '/')) |i| return repo[i + 1 ..];
    return repo;
}
