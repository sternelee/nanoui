//! The frame around a page: what a window wide enough for a desktop shows,
//! and what a phone shows. Narrow, the app is exactly the screen in the
//! hand — the board, Machines, Settings, a session. Wide, a quiet sidebar
//! keeps the machine that is this Mac visible beside the page, with the
//! remote link under it, in the manner of herdr's own window.
const std = @import("std");
const nanoui = @import("nanoui");
const ui = nanoui.ui;
const state = @import("state.zig");
const theme = @import("theme.zig");
const kit = @import("kit.zig");
const board = @import("board.zig");
const machines = @import("machines.zig");
const settings = @import("settings.zig");
const session = @import("session.zig");
const live = @import("live.zig");

const th = kit.th;

/// The width at which a sidebar earns its place, in points.
pub const wide_at: f32 = 900;
pub const side_width: f32 = 248;
/// How wide a page's content goes on a desktop, in points.
const max_content: f32 = 760;

pub fn view(s: *state.State, c: *ui.Context) void {
    s.wide = c.size.w >= wide_at;
    if (!s.wide) return page(s, c);

    const root = ui.div(c).row().sizeFull();
    defer root.end();
    {
        const side = ui.div(c).column().w(side_width).hFull()
            .bg(th.surface).border(th.hairline);
        defer side.end();
        sidebar(s, c);
    }
    {
        // The page fills what the sidebar leaves; its own root says so. Its
        // width is arithmetic, not flex: a page in a box of the wrong size is
        // the one thing this frame must never draw.
        const main = ui.div(c).column().w(@max(0, c.size.w - side_width)).hFull();
        defer main.end();
        page(s, c);
    }
}

/// The page itself. Wide, it keeps a column of its own, centred: a phone's
/// page stretched across a desktop reads as a mistake.
fn page(s: *state.State, c: *ui.Context) void {
    if (!s.wide) return pageBody(s, c);
    // Every box here has an explicit width: a `wFull` nested in a box that
    // sizes itself to its content collapses to that content's width.
    const main_w = @max(0, c.size.w - side_width);
    const spare = @max(0, (main_w - max_content) / 2);
    const wrap = ui.div(c).column().w(main_w).hFull().pl(spare).pr(spare);
    defer wrap.end();
    pageBody(s, c);
}

/// The screen in the hand: one page at a time.
fn pageBody(s: *state.State, c: *ui.Context) void {
    switch (s.screen) {
        .board => board.view(s, c),
        .machines => machines.view(s, c),
        .settings => settings.view(s, c),
        .session => session.view(s, c),
    }
}

fn sidebar(s: *state.State, c: *ui.Context) void {
    const pad: f32 = 14;
    {
        const brand = ui.div(c).row().itemsCenter().wFull().h(52).px(pad).gap(9);
        defer brand.end();
        ui.icon(c, "square.terminal", .{ .size = 17, .color = th.text });
        ui.text(c, "herdr", .{ .size = 17, .weight = .semibold, .color = th.text });
        const spacer = ui.div(c).row().grow();
        spacer.end();
        ui.text(c, "v0.1", .{ .size = 11, .weight = .medium, .color = th.text_tertiary });
    }

    label(c, "Workspace", pad);
    navRow(s, c, .board, "layout-dashboard", "Board", pad);
    navRow(s, c, .machines, "server", "Machines", pad);
    navRow(s, c, .settings, "settings", "Settings", pad);

    label(c, "This Mac", pad);
    thisMac(s, c, pad);

    // The remote link sits at the foot, where a phone's thumb is not.
    const spacer = ui.div(c).column().grow();
    spacer.end();
    label(c, "Remote", pad);
    remote(s, c, pad);
    const foot = ui.div(c).h(14);
    foot.end();
}

fn label(c: *ui.Context, text: []const u8, pad: f32) void {
    const box = ui.div(c).row().wFull().pt(18).pb(6).px(pad);
    defer box.end();
    ui.text(c, text, .{ .size = 10.5, .weight = .semibold, .color = th.text_tertiary, .tracking = 0.08 });
}

fn navRow(s: *state.State, c: *ui.Context, screen: state.Screen, icon: []const u8, text: []const u8, pad: f32) void {
    const on = s.screen == screen;
    const row = ui.div(c).row().itemsCenter().wFull().h(34).gap(9)
        .pl(pad - 8).pr(pad).rounded(theme.Radius.sm).control();
    defer row.end();
    if (on) {
        _ = row.bg(th.accentWash());
        ui.icon(c, icon, .{ .size = 15, .color = th.accent_text });
        ui.text(c, text, .{ .size = 13.5, .weight = .medium, .color = th.text });
    } else {
        _ = row.hover(th.press_tint);
        ui.icon(c, icon, .{ .size = 15, .color = th.text_secondary });
        ui.text(c, text, .{ .size = 13.5, .weight = .regular, .color = th.text_secondary });
    }
    if (row.clicked()) {
        s.screen = screen;
        s.sheet = .none;
    }
}

/// The machine the app is running on: a real host in this very process, so
/// the sidebar has something true to show before any SSH arrives.
fn thisMac(s: *state.State, c: *ui.Context, pad: f32) void {
    const snap = s.local.snapshot();
    const link: @import("model.zig").Link = switch (snap.phase) {
        .ready => .online,
        .failed => .offline,
        .connecting => .connecting,
        .idle => .offline,
    };
    const card = ui.div(c).column().wFull().p(10).gap(6)
        .bg(th.fill).rounded(theme.Radius.md).border(th.hairline)
        .pl(pad - 6).pr(pad - 4).control();
    defer card.end();

    const head = ui.div(c).row().itemsCenter().gap(7).wFull();
    defer head.end();
    kit.linkDot(c, link, 6);
    ui.text(c, "This Mac", .{ .size = 13, .weight = .semibold, .color = th.text });
    const grow = ui.div(c).row().grow();
    grow.end();
    ui.text(c, switch (snap.phase) {
        .ready => "local",
        .connecting => "starting…",
        .failed => "failed",
        .idle => "idle",
    }, .{ .size = 10.5, .weight = .medium, .color = if (snap.phase == .ready) th.done else th.text_tertiary });

    var line: [192]u8 = undefined;
    const meta = switch (snap.phase) {
        .ready => std.fmt.bufPrint(&line, "{d} entries · {d} routes", .{ snap.file_count, snap.routes }) catch "ready",
        .failed => std.fmt.bufPrint(&line, "{s}", .{snap.failure()}) catch "failed",
        else => "the app's own host",
    };
    ui.text(c, meta, .{ .size = 11, .weight = .regular, .color = th.text_secondary });

    if (card.clicked()) s.screen = .machines;
}

fn remote(s: *state.State, c: *ui.Context, pad: f32) void {
    const snap = s.link.snapshot();
    const link: @import("model.zig").Link = switch (snap.phase) {
        .ready => .online,
        .failed => .offline,
        .connecting => .connecting,
        .idle => .offline,
    };
    const card = ui.div(c).column().wFull().py(10).pl(pad - 6).pr(pad - 4).gap(6)
        .bg(th.fill).rounded(theme.Radius.md).border(th.hairline);
    defer card.end();

    const head = ui.div(c).row().itemsCenter().gap(7).wFull();
    defer head.end();
    kit.linkDot(c, link, 6);
    const name = switch (snap.phase) {
        .ready, .connecting => snap.host(),
        .failed => snap.host(),
        .idle => "No machine yet",
    };
    ui.text(c, name, .{ .size = 12.5, .weight = .medium, .color = th.text });

    const hint = ui.div(c).row().itemsCenter().gap(6).wFull();
    defer hint.end();
    ui.text(c, switch (snap.phase) {
        .ready => "ready",
        .connecting => "connecting…",
        .failed => "unreachable",
        .idle => "ssh, pinned key",
    }, .{ .size = 11, .weight = .regular, .color = if (snap.phase == .failed) th.danger_text else th.text_secondary });
    const grow = ui.div(c).row().grow();
    grow.end();
    const act = kit.textAction(c, if (snap.phase == .ready or snap.phase == .connecting) "View" else "Connect", th.accent_text);
    defer act.end();
    _ = act.pr(pad - 4);
    if (act.clicked()) {
        s.screen = .machines;
        if (snap.phase != .ready) s.sheet = .connect;
    }
}

test "the frame's breakpoint is a phone and a desktop" {
    try std.testing.expect(wide_at > 390);
    try std.testing.expect(wide_at < 1440);
    try std.testing.expectEqual(@as(usize, 4), @typeInfo(state.Screen).@"enum".field_names.len);
}
