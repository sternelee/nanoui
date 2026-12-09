//! The pieces every screen is made of: rows, bars, chips, sheets and the
//! shapes that say a state. A screen picks from here; it never sets a hex
//! value, and it never draws its own press feedback.
const std = @import("std");
const ui = @import("nanoui").ui;
const model = @import("model.zig");
const theme = @import("theme.zig");
const state = @import("state.zig");

pub const th = theme.ink;
pub const tx = theme.tx;
pub const mn = theme.mn;
pub const Gap = theme.Gap;
pub const Radius = theme.Radius;
pub const Size = theme.IconSize;
pub const tm = theme.motion;

/// The height of a row that is a control (a list row, a bar's action).
pub const tap = 44.0;
/// A list row, which has room for two lines of text.
pub const row_height = 68.0;

/// One full-width control row: a press veil and a 0.985 scale the moment the
/// pointer goes down (not when it comes up), and a hairline the caller draws.
pub fn pressRow(c: *ui.Context, k: []const u8, height: f32) ui.Div {
    ui.key(c, k);
    const f = ui.motion.frame(c, .{
        .press = .{ .scale = tm.press_scale, .background = th.press_tint },
        .transition = .{ .spring = tm.press },
    });
    return ui.div(c).row().itemsCenter().h(height).px(Gap.gutter).motion(f).control();
}

/// The divider between rows, inset to the page's margin.
pub fn hairline(c: *ui.Context) void {
    ui.div(c).h(1).wFull().bg(th.hairline).px(Gap.gutter).end();
}

/// A card: the one container the board uses, for the agent that needs you.
pub fn card(c: *ui.Context) ui.Div {
    return ui.div(c).column().wFull().bg(th.surface).rounded(Radius.md).border(th.hairline).p(Gap.lg).gap(Gap.md);
}

/// A status shape. The shape says the state on its own: colour is a second
/// channel, never the only one.
pub fn statusGlyph(c: *ui.Context, st: model.Status, size: f32) void {
    switch (st) {
        .needs_you => {
            const disc = ui.div(c).size(size, size).roundedFull().bg(th.blocked).center();
            defer disc.end();
            ui.div(c).w(size * 0.11).h(size * 0.42).roundedFull().bg(th.on_status).end();
        },
        .working => ui.icon(c, "circle.lefthalf.filled", .{ .size = size, .color = th.working }),
        .to_review => ui.icon(c, "checkmark.circle.fill", .{ .size = size, .color = th.done }),
        .idle => ui.icon(c, "circle", .{ .size = size, .color = th.text_tertiary }),
        .offline => ui.icon(c, "circle.dotted", .{ .size = size, .color = th.text_tertiary }),
    }
}

/// A machine's link: a filled dot when it is up, a ring when it is not, and
/// a ring with a core when it holds something that needs you.
pub fn linkDot(c: *ui.Context, link: model.Link, size: f32) void {
    switch (link) {
        .online => ui.div(c).size(size, size).roundedFull().bg(th.done).end(),
        .connecting => ui.div(c).size(size, size).roundedFull().border(th.text_tertiary).end(),
        .blocked => {
            const ring = ui.div(c).size(size, size).roundedFull().border(th.blocked).center();
            defer ring.end();
            ui.div(c).size(size * 0.44, size * 0.44).roundedFull().bg(th.blocked).end();
        },
        .offline => ui.div(c).size(size, size).roundedFull().border(th.text_tertiary.alpha(0.45)).end(),
    }
}

/// The trailing mark of anything that opens something else.
pub fn chevron(c: *ui.Context) void {
    ui.icon(c, "chevron.right", .{ .size = 14, .color = th.text_tertiary });
}

/// A count beside a title: tabular, so a change doesn't move it.
pub fn countBadge(c: *ui.Context, n: usize, color: ui.Color) void {
    const pill = ui.div(c).h(18).minW(18).px(5).roundedFull().bg(color.alpha(0.16)).center();
    defer pill.end();
    const buf = c.print("{d}", .{n});
    ui.text(c, buf, .{ .size = 11, .weight = .bold, .line_height = 14, .tabular = true, .color = color });
}

/// A 44-point square action in a bar, its icon the only thing drawn.
pub fn barIcon(c: *ui.Context, name: []const u8, color: ui.Color) ui.Div {
    const f = ui.motion.frame(c, .{
        .press = .{ .scale = 0.92, .background = th.press_tint },
        .transition = .{ .spring = tm.press },
    });
    const d = ui.div(c).size(tap, tap).roundedFull().center().control().motion(f);
    ui.icon(c, name, .{ .size = Size.bar, .color = color });
    return d;
}

/// A text action ("+ Add a machine", "Answer one by one"): quiet, accent,
/// and never taller than its row lets it be.
pub fn textAction(c: *ui.Context, label: []const u8, color: ui.Color) ui.Div {
    const f = ui.motion.frame(c, .{
        .press = .{ .opacity = 0.6 },
        .transition = .{ .spring = tm.press },
    });
    const d = ui.div(c).h(tap).px(Gap.sm).itemsCenter().justifyCenter().control().motion(f);
    ui.text(c, label, .{ .size = 13, .weight = .semibold, .line_height = 18, .color = color });
    return d;
}

/// What tapping a section header did.
pub const HeaderHit = enum { none, fold, action };

/// A section header: its title, an optional count, and an optional trailing
/// text action. Tapping the title folds the section; tapping the action does
/// what it says.
pub fn sectionHeader(c: *ui.Context, title: []const u8, count: usize, count_color: ui.Color, folded: bool, action_label: ?[]const u8) HeaderHit {
    const bar = ui.div(c).row().itemsCenter().h(tap).wFull().px(Gap.gutter).gap(6).control();
    ui.icon(c, if (folded) "chevron.right" else "chevron.down", .{ .size = 12, .color = th.text_tertiary });
    ui.text(c, title, .{ .size = 13, .weight = .semibold, .line_height = 18, .color = th.text_secondary });
    if (count > 0) countBadge(c, count, count_color);
    ui.spacer(c);
    var hit: HeaderHit = .none;
    if (action_label) |label| {
        const action = textAction(c, label, th.accent_text);
        if (action.clicked()) hit = .action;
        action.end();
    }
    if (hit == .none and bar.clicked()) hit = .fold;
    bar.end();
    return hit;
}

/// The value of a setting, or where it leads: text at the end of a row.
pub fn rowMeta(c: *ui.Context, text: []const u8) void {
    ui.text(c, text, .{ .size = 13.5, .line_height = 18, .color = th.text_tertiary });
}

/// A row's title and subtitle, the part left of its trailing slot.
pub fn rowTitles(c: *ui.Context, title: []const u8, title_style: ui.TextStyle, subtitle: []const u8) void {
    const col = ui.div(c).column().grow().gap(Gap.hair);
    defer col.end();
    ui.text(c, title, title_style);
    if (subtitle.len > 0) ui.text(c, subtitle, tx.secondary);
}

/// The words a machine is: `mac-studio · herdr 0.9.5`.
pub fn machineLine(c: *ui.Context, m: model.Machine, n_agents: usize) []const u8 {
    if (n_agents == 0) return c.print("{s} · {s}", .{ m.version, m.link.label() });
    return c.print("{s} · {d} agents", .{ m.version, n_agents });
}

/// The grabber a sheet has at its top edge.
pub fn grabber(c: *ui.Context) void {
    const row_box = ui.div(c).row().wFull().justifyCenter().py(4);
    defer row_box.end();
    ui.div(c).size(36, 4).roundedFull().bg(th.faint()).end();
}

/// The transient message lane: one message, at the bottom of the page, over
/// the content and under a sheet. It is the only inverse surface in the app.
pub fn toast(c: *ui.Context, s: *state.State) void {
    if (!s.toastUp()) return;
    const wrap = ui.div(c).fixed().wFull().hFull().layer(3).justifyEnd().itemsCenter()
        .px(Gap.gutter).pb(if (s.screen == .session) 96 else Gap.xl);
    defer wrap.end();
    const f = ui.motion.frame(c, .{
        .initial = .{ .y = 16, .opacity = 0 },
        .transition = .{ .spring = tm.arrival },
    });
    const box = ui.div(c).wFull().maxW(520).bg(th.inverse_surface).rounded(Radius.sm)
        .px(14).py(10).shadow(theme.float_shadow).motion(f);
    defer box.end();
    ui.text(c, s.toastText(), .{ .size = 14, .line_height = 19, .color = th.on_inverse });
}

/// A bottom sheet over the page: a scrim that closes it, the panel, and a
/// grabber. `draw` fills the panel below its title.
pub fn sheet(
    c: *ui.Context,
    s: *state.State,
    title: []const u8,
    ptr: anytype,
    comptime draw: fn (@TypeOf(ptr), *ui.Context) void,
) void {
    const scrim = ui.div(c).fixed().wFull().hFull().layer(4).bg(th.scrim).occlude();
    const dismissed = scrim.clicked();
    scrim.end();

    const wrap = ui.div(c).fixed().wFull().hFull().layer(5).justifyEnd().itemsStretch().occlude()
        .px(Gap.sm).pb(Gap.sm);
    defer wrap.end();

    const f = ui.motion.frame(c, .{
        .initial = .{ .y = 32, .opacity = 0 },
        .transition = .{ .spring = tm.arrival },
    });
    const panel = ui.div(c).wFull().maxW(560).bg(th.surface).rounded(Radius.lg)
        .border(th.hairline).p(Gap.lg).gap(Gap.md).shadow(theme.float_shadow).motion(f);
    defer panel.end();

    grabber(c);
    const heading = ui.div(c).row().itemsCenter().wFull().gap(Gap.sm);
    ui.text(c, title, tx.title);
    ui.spacer(c);
    const close = barIcon(c, "xmark", th.text_tertiary);
    const closed = close.clicked();
    close.end();
    heading.end();
    if (closed or dismissed) {
        s.sheet = .none;
        c.changed = true;
    }

    draw(ptr, c);
}

/// A pushed page's bar: the back arrow, then the title. The caller adds its
/// trailing actions inside `bar` and ends it.
pub const Bar = struct { bar: ui.Div, back: bool };

pub fn pageBar(c: *ui.Context, title: []const u8) Bar {
    const bar = ui.div(c).row().itemsCenter().wFull().h(56).px(Gap.gutter).gap(Gap.xs);
    const back = barIcon(c, "chevron.left", th.text);
    const hit = back.clicked();
    back.end();
    ui.text(c, title, tx.bar_title);
    ui.spacer(c);
    return .{ .bar = bar, .back = hit };
}

/// A switch row: the whole row is the target, and the knob glides.
pub fn switchRow(c: *ui.Context, label: []const u8, value: *bool) bool {
    const row = pressRow(c, label, 56);
    ui.text(c, label, tx.cell);
    ui.spacer(c);
    const t = ui.motion.number(c, c.print("{s}/knob", .{label}), if (value.*) 1 else 0, .{ .spring = tm.press });
    const track = ui.div(c).w(44).h(26).roundedFull()
        .bg(th.fill.mix(th.accent, t))
        .border(if (value.*) th.accent else th.control_border);
    const knob = ui.div(c).size(22, 22).roundedFull().absolute()
        .offset(2 + t * 18, 2).bg(th.text_secondary.mix(ui.Color.white, t));
    knob.end();
    track.end();
    const hit = row.clicked();
    row.end();
    if (hit) {
        value.* = !value.*;
        c.changed = true;
    }
    return hit;
}

/// A button that must be held: the destructive actions, and a standing grant.
/// Returns true on the frame the hold completes.
pub fn holdButton(c: *ui.Context, s: *state.State, id: []const u8, label: []const u8, danger: bool) bool {
    const hold_id = c.print("hold/{s}", .{id});
    const holding = s.holdingIs(hold_id);
    const f = ui.motion.frame(c, .{
        .press = .{ .scale = 0.98 },
        .transition = .{ .spring = tm.press },
    });
    const bg: ui.Color = if (danger) th.wash(th.danger) else th.fill;
    const edge: ui.Color = if (holding) th.armedEdge(if (danger) th.danger else th.accent) else th.hairline;
    const row = ui.div(c).row().itemsCenter().h(44).wFull().px(14).gap(Gap.sm)
        .bg(bg).rounded(Radius.sm).border(edge).motion(f).control();
    const tone: ui.Color = if (danger) th.danger_text else th.text;
    ui.text(c, if (holding) "Hold to confirm…" else label, .{ .size = 14.5, .weight = .semibold, .line_height = 18, .color = tone });
    ui.spacer(c);
    if (!holding) ui.icon(c, "hand.raised", .{ .size = 13, .color = th.text_tertiary });
    const it = row.interaction();
    var done = false;
    if (it.pressed) {
        if (!holding) s.holdStart(hold_id);
        s.held += c.frame_time;
        c.changed = true;
        if (s.held >= 0.7) {
            s.holdClear();
            done = true;
        }
    } else if (holding) {
        s.holdClear();
    }
    row.end();
    return done;
}

/// The one primary action of a sheet.
pub fn primaryButton(c: *ui.Context, label: []const u8) bool {
    const f = ui.motion.frame(c, .{
        .press = .{ .scale = 0.98, .opacity = 0.9 },
        .transition = .{ .spring = tm.press },
    });
    const bt = ui.div(c).row().itemsCenter().justifyCenter().h(48).wFull()
        .bg(th.accent).rounded(Radius.sm).motion(f).control();
    ui.text(c, label, .{ .size = 15, .weight = .semibold, .line_height = 20, .color = th.on_accent });
    const hit = bt.clicked();
    bt.end();
    return hit;
}

test "a glyph names each state once" {
    // The enum is exhaustive by construction; this pins the count so a new
    // state cannot slip in without a shape.
    try std.testing.expectEqual(@as(usize, 5), std.enums.values(model.Status).len);
}
