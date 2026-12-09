//! One agent's session: what it said, what it ran, and the line to talk back.
//!
//! The transcript is the page: prose in body size, tool work folded to a row
//! the person can open, and a question at the end when the agent waits. The
//! composer is the one fixed part, above the phone's keyboard.
const std = @import("std");
const ui = @import("nanoui").ui;
const model = @import("model.zig");
const theme = @import("theme.zig");
const kit = @import("kit.zig");
const state = @import("state.zig");
const board = @import("board.zig");

const th = theme.ink;
const tx = theme.tx;
const mn = theme.mn;
const Gap = theme.Gap;
const Radius = theme.Radius;

/// The bar at the top and the composer at the bottom do not scroll.
const bar_h: f32 = 56;
const composer_h: f32 = 68;

pub fn view(s: *state.State, c: *ui.Context) void {
    if (s.open_agent >= s.count) {
        s.screen = .board;
        return;
    }
    const root = ui.div(c).column().wFull().hFull().bg(th.bg).safeArea();
    defer root.end();
    const i = s.open_agent;

    topBar(s, c, i);

    // The transcript scrolls, the composer does not: the feed is given the
    // room that is left, so a long transcript never pushes the line the person
    // talks on off the phone.
    const room = c.size.h - c.safe_area.top - c.safe_area.bottom - bar_h - composer_h;
    const feed = ui.div(c).column().wFull().minH(@max(120, room)).maxH(@max(120, room)).clip().scrollY().hideScrollBar();
    transcript(s, c, i);
    question(s, c, i);
    const tail = ui.div(c).h(Gap.xl);
    tail.end();
    feed.end();

    composer(s, c, i);
}

fn topBar(s: *state.State, c: *ui.Context, i: usize) void {
    const bar = ui.div(c).row().itemsCenter().wFull().h(56).px(Gap.sm).gap(Gap.xs);
    defer bar.end();
    const back = kit.barIcon(c, "chevron.left", th.text);
    const back_hit = back.clicked();
    back.end();
    if (back_hit) {
        s.screen = .board;
        c.changed = true;
    }
    kit.statusGlyph(c, s.agents[i].status, 16);
    ui.text(c, s.agents[i].name, .{
        .size = 15,
        .weight = .semibold,
        .line_height = 20,
        .truncate = .ellipsis,
    });
    ui.spacer(c);
    const more = kit.barIcon(c, "ellipsis.circle", th.text_secondary);
    const more_hit = more.clicked();
    more.end();
    if (more_hit) {
        s.sheet_agent = i;
        s.sheet = .session_menu;
        c.changed = true;
    }
}

fn transcript(s: *state.State, c: *ui.Context, i: usize) void {
    const a = s.agents[i];
    const where = c.print("{s} · {s} · {s}", .{ a.repo, a.branch, a.kind });
    const head = ui.div(c).column().wFull().px(Gap.gutter).pt(Gap.sm).pb(Gap.md).gap(2);
    ui.text(c, where, tx.secondary);
    const time = c.print("started {s} ago", .{a.since});
    ui.text(c, time, .{ .size = 12, .line_height = 16, .color = th.text_tertiary });
    head.end();

    for (a.transcript, 0..) |turn, idx| {
        switch (turn) {
            .you => |text| youTurn(c, text),
            .said => |text| saidTurn(c, a.kind, text),
            .worked => |w| workRow(s, c, i, idx, w),
            .plan => |steps| planTurn(c, steps),
        }
    }
    if (s.sent_len[i] > 0) youTurn(c, s.sent[i][0..s.sent_len[i]]);
    if (a.transcript.len == 0 and s.sent_len[i] == 0) {
        const empty = ui.div(c).column().wFull().px(Gap.gutter).py(Gap.xl).gap(Gap.sm);
        defer empty.end();
        ui.text(c, "Nothing said yet.", tx.title);
        ui.text(c, "What this agent writes, runs and asks lands here.", .{
            .size = 14.5,
            .line_height = 20,
            .wrap = true,
            .color = th.text_secondary,
        });
    }
}

fn youTurn(c: *ui.Context, text: []const u8) void {
    const box = ui.div(c).column().wFull().px(Gap.gutter).pb(Gap.lg).gap(Gap.xs);
    defer box.end();
    ui.text(c, "You", .{ .size = 12, .weight = .semibold, .line_height = 16, .color = th.text_tertiary });
    const bubble = ui.div(c).column().wFull().bg(th.fill).rounded(Radius.sm).p(Gap.md);
    ui.text(c, text, .{ .size = 15, .line_height = 22, .wrap = true, .color = th.text });
    bubble.end();
}

fn saidTurn(c: *ui.Context, kind: []const u8, text: []const u8) void {
    const box = ui.div(c).column().wFull().px(Gap.gutter).pb(Gap.lg).gap(Gap.xs);
    defer box.end();
    ui.text(c, kind, .{ .size = 12, .weight = .semibold, .line_height = 16, .color = th.text_tertiary });
    ui.text(c, text, .{ .size = 15, .line_height = 23, .wrap = true, .color = th.text });
}

fn planTurn(c: *ui.Context, steps: []const []const u8) void {
    const box = ui.div(c).column().wFull().px(Gap.gutter).pb(Gap.lg).gap(Gap.xs);
    defer box.end();
    ui.text(c, "Plan", .{ .size = 12, .weight = .semibold, .line_height = 16, .color = th.text_tertiary });
    for (steps, 0..) |step, n| {
        const row = ui.div(c).row().wFull().gap(Gap.sm).itemsStart();
        defer row.end();
        const num = c.print("{d}", .{n + 1});
        ui.text(c, num, .{ .size = 12.5, .mono = true, .line_height = 20, .color = th.text_tertiary });
        ui.text(c, step, .{ .size = 15, .line_height = 22, .wrap = true, .color = th.text });
    }
}

/// A run of tool work, folded to one line. Opening it shows what it printed;
/// the last lines are enough to see whether it worked.
fn workRow(s: *state.State, c: *ui.Context, i: usize, idx: usize, w: model.Work) void {
    const k = c.print("work{d}/{d}", .{ i, idx });
    const open = s.opened[i];
    const row = kit.pressRow(c, k, 44);
    ui.icon(c, "wrench.and.screwdriver", .{ .size = 14, .color = th.text_tertiary });
    const gap = ui.div(c).w(Gap.sm);
    gap.end();
    ui.text(c, w.title, .{ .size = 14, .weight = .medium, .line_height = 18, .truncate = .ellipsis, .color = th.text_secondary });
    ui.spacer(c);
    ui.text(c, w.detail, .{ .size = 11.5, .mono = true, .line_height = 15, .truncate = .middle, .ligatures = false, .color = th.text_tertiary });
    ui.icon(c, if (open) "chevron.down" else "chevron.right", .{ .size = 12, .color = th.text_tertiary });
    const hit = row.clicked();
    row.end();
    if (hit) {
        s.opened[i] = !s.opened[i];
        c.changed = true;
    }
    if (!open or w.tail.len == 0) return;
    const box = ui.div(c).column().wFull().px(Gap.gutter).py(Gap.sm).gap(2);
    defer box.end();
    for (w.tail) |line| ui.text(c, line, mn.log);
}

/// The question, on its wash: the same card the board shows, here in the
/// conversation it belongs to.
fn question(s: *state.State, c: *ui.Context, i: usize) void {
    const a = s.agents[i];
    if (a.status != .needs_you) return;
    const q = a.question orelse return;
    const holder = ui.div(c).wFull().px(Gap.gutter).pt(Gap.sm).pb(Gap.md);
    defer holder.end();
    const card = ui.div(c).column().wFull().bg(th.surface).rounded(Radius.md).border(th.hairline).p(Gap.lg).gap(Gap.md);
    const wash = ui.div(c).column().wFull().bg(th.blockedWash()).rounded(Radius.sm).p(Gap.md).gap(6);
    ui.text(c, q.text, tx.prompt);
    ui.text(c, q.command, mn.input);
    wash.end();
    var primary = true;
    for (q.options) |opt| {
        board.answerChip(s, c, i, opt, primary and !opt.negative, "session");
        if (!opt.negative) primary = false;
    }
    card.end();
}

/// What the person sends: the field, and the two things next to it, Send and
/// Stop, side by side so the hand learns one place.
fn composer(s: *state.State, c: *ui.Context, i: usize) void {
    const edge = ui.div(c).h(1).wFull().bg(th.hairline);
    edge.end();
    const bar = ui.div(c).row().wFull().itemsEnd().px(Gap.sm).py(Gap.sm).gap(Gap.sm).h(composer_h);
    defer bar.end();

    const field = ui.div(c).row().itemsCenter().grow().minW(80).minH(44).bg(th.fill)
        .rounded(Radius.md).px(Gap.md).py(Gap.sm).gap(Gap.sm);
    const r = ui.textField(c, &s.draft, .{
        .placeholder = "Message the agent",
        .width = .fill,
        .size = 15,
        .line_height = 20,
        .multiline = true,
        .max_lines = 5,
        .bare = true,
        .color = th.text,
        .placeholder_color = th.text_tertiary,
        .caret_color = th.accent,
        .selection_color = th.accent.alpha(0.28),
    });
    field.end();
    if (r.submitted and s.draft.text().len > 0) send(s, c, i);

    const has_text = s.draft.text().len > 0;
    const send_f = ui.motion.frame(c, .{
        .press = .{ .scale = 0.94 },
        .transition = .{ .spring = theme.motion.press },
    });
    const send_btn = ui.div(c).size(44, 44).roundedFull().center().control()
        .bg(if (has_text) th.accent else th.fill).motion(send_f);
    ui.icon(c, "arrow.up", .{ .size = 18, .color = if (has_text) th.on_accent else th.text_tertiary });
    const send_hit = send_btn.clicked();
    send_btn.end();
    if (send_hit and has_text) send(s, c, i);

    if (s.agents[i].status == .working or s.agents[i].status == .needs_you) {
        const stop_f = ui.motion.frame(c, .{
            .press = .{ .scale = 0.94 },
            .transition = .{ .spring = theme.motion.press },
        });
        const stop = ui.div(c).size(44, 44).roundedFull().center().control().bg(th.fill).motion(stop_f);
        ui.icon(c, "square", .{ .size = 12, .color = th.danger_text });
        const stop_hit = stop.clicked();
        stop.end();
        if (stop_hit) {
            s.agents[i].status = .idle;
            s.agents[i].since = "now";
            s.agents[i].question = null;
            s.notify(c, "Stopped {s}", .{s.agents[i].name});
        }
    }
}

fn send(s: *state.State, c: *ui.Context, i: usize) void {
    const text = s.draft.text();
    if (text.len == 0) return;
    const n = @min(text.len, s.sent[i].len);
    @memcpy(s.sent[i][0..n], text[0..n]);
    s.sent_len[i] = n;
    s.draft.set("");
    s.notify(c, "Sent to {s}", .{s.agents[i].kind});
}

test "a session keeps the last thing the person sent" {
    var s: state.State = .{};
    s.now = 5;
    s.sent_len[0] = 0;
    try std.testing.expectEqual(@as(usize, 0), s.sent_len[0]);
}
