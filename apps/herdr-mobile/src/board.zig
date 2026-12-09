//! The board: what needs the person, in the order the app can accept it.
//!
//! Sections never regroup by project; only Needs you is loud and only the
//! first waiting request is a card. A row that is not a control is a card's
//! content; a row that is, draws its own press feedback (`kit.pressRow`).
const std = @import("std");
const ui = @import("nanoui").ui;
const model = @import("model.zig");
const theme = @import("theme.zig");
const kit = @import("kit.zig");
const state = @import("state.zig");

const th = theme.ink;
const tx = theme.tx;
const mn = theme.mn;
const Gap = theme.Gap;
const Radius = theme.Radius;
const tm = theme.motion;

pub fn view(s: *state.State, c: *ui.Context) void {
    const root = ui.div(c).column().wFull().hFull().bg(th.bg).safeArea();
    defer root.end();

    // A new card arms itself: nothing on it answers until 450 ms pass.
    const att = s.attention();
    if (s.card_agent != att) {
        s.card_agent = att;
        s.armed_at = s.now + 0.45;
    }

    topBar(s, c);

    const feed = ui.div(c).column().wFull().grow().scrollY().hideScrollBar();
    defer feed.end();

    heading(s, c);
    if (s.count == 0) {
        emptyFleet(c);
        return;
    }
    recentlyAnswered(s, c);
    needsYou(s, c);
    section(s, c, .working);
    section(s, c, .to_review);
    idle(s, c);
    const tail = ui.div(c).h(Gap.xl);
    tail.end();
}

fn topBar(s: *state.State, c: *ui.Context) void {
    const bar = ui.div(c).row().itemsCenter().wFull().h(56).px(Gap.gutter).gap(Gap.sm);
    defer bar.end();

    const chip = ui.div(c).row().itemsCenter().h(kit.tap).gap(7).control();
    const link: model.Link = if (s.statusCount(.needs_you) > 0) .blocked else .online;
    kit.linkDot(c, link, 8);
    const text = c.print("{d} of {d} machines", .{ s.machinesOnline(), s.machines.len });
    ui.text(c, text, .{ .size = 13.5, .line_height = 18, .color = th.text_secondary });
    const chip_hit = chip.clicked();
    chip.end();
    if (chip_hit) {
        s.screen = .machines;
        c.changed = true;
    }

    ui.spacer(c);
    const add = kit.barIcon(c, "plus", th.text);
    const add_hit = add.clicked();
    add.end();
    if (add_hit) {
        s.blankName();
        s.sheet = .new_session;
        c.changed = true;
    }
    const gear = kit.barIcon(c, "gearshape", th.text);
    const gear_hit = gear.clicked();
    gear.end();
    if (gear_hit) {
        s.screen = .settings;
        c.changed = true;
    }
}

fn heading(s: *state.State, c: *ui.Context) void {
    const box = ui.div(c).column().wFull().px(Gap.gutter).pt(Gap.xs).pb(Gap.md).gap(Gap.sm);
    ui.text(c, "Agents", tx.large_title);

    const counts = ui.div(c).row().itemsCenter().gap(6).wFull();
    const need = s.statusCount(.needs_you);
    if (need > 0) {
        const loud = c.print("{d} need you", .{need});
        ui.text(c, loud, .{ .size = 13.5, .weight = .semibold, .line_height = 18, .color = th.blocked_text });
    } else {
        ui.text(c, "nothing waiting", .{ .size = 13.5, .line_height = 18, .color = th.text_secondary });
    }
    sep(c);
    countPart(c, s.statusCount(.to_review), "to review");
    sep(c);
    countPart(c, s.statusCount(.working), "working");
    ui.spacer(c);
    ui.text(c, "heard just now", .{ .size = 12, .weight = .medium, .line_height = 16, .color = th.text_tertiary });
    counts.end();

    const offline = s.machinesKnown() - s.machinesOnline();
    if (offline > 0) {
        const line = c.print("{d} not connected", .{offline});
        ui.text(c, line, .{ .size = 12, .weight = .medium, .line_height = 16, .color = th.text_tertiary });
    }
    box.end();
}

fn countPart(c: *ui.Context, n: usize, word: []const u8) void {
    const line = c.print("{d} {s}", .{ n, word });
    ui.text(c, line, .{ .size = 13.5, .line_height = 18, .color = th.text_secondary });
}

fn sep(c: *ui.Context) void {
    ui.text(c, "·", .{ .size = 13.5, .line_height = 18, .color = th.text_tertiary });
}

/// The quiet strip of questions answered in the last few seconds: they keep
/// their words, and their answer, until they settle into Working.
fn recentlyAnswered(s: *state.State, c: *ui.Context) void {
    var shown: usize = 0;
    for (0..s.count) |i| {
        if (!s.answeredRecently(i)) continue;
        if (shown == 0) {
            const head = ui.div(c).row().itemsCenter().h(kit.tap).wFull().px(Gap.gutter).gap(6);
            defer head.end();
            ui.text(c, "Recently answered", .{ .size = 13, .weight = .semibold, .line_height = 18, .color = th.text_tertiary });
        }
        shown += 1;
        answeredRow(s, c, i);
    }
}

fn needsYou(s: *state.State, c: *ui.Context) void {
    var order: [model.max_agents]usize = undefined;
    const all = s.inStatus(.needs_you, &order);
    var waiting: [model.max_agents]usize = undefined;
    var n: usize = 0;
    for (all) |i| {
        if (!s.answeredRecently(i)) {
            waiting[n] = i;
            n += 1;
        }
    }
    const list = waiting[0..n];
    if (list.len == 0) return;

    const head = ui.div(c).row().itemsCenter().h(kit.tap).wFull().px(Gap.gutter).gap(6);
    ui.text(c, "Needs you", .{ .size = 13, .weight = .semibold, .line_height = 18, .color = th.blocked_text });
    kit.countBadge(c, list.len, th.blocked_text);
    ui.spacer(c);
    if (list.len > 1) {
        const all_btn = kit.textAction(c, "Answer one by one", th.accent_text);
        const hit = all_btn.clicked();
        all_btn.end();
        if (hit) {
            _ = s.answerRest(c);
            c.changed = true;
        }
    }
    head.end();

    agentCard(s, c, list[0]);
    for (list[1..]) |i| agentRow(s, c, i, .needs_you);
}

fn section(s: *state.State, c: *ui.Context, st: model.Status) void {
    var order: [model.max_agents]usize = undefined;
    const list = s.inStatus(st, &order);
    if (list.len == 0) return;
    const folded = switch (st) {
        .working => s.folded_working,
        .to_review => s.folded_review,
        else => false,
    };
    const action: ?[]const u8 = if (st == .to_review) "Mark all reviewed" else null;
    const hit = kit.sectionHeader(c, st.label(), list.len, theme.statusTextColor(st), folded, action);
    switch (hit) {
        .fold => {
            if (st == .working) s.folded_working = !s.folded_working;
            if (st == .to_review) s.folded_review = !s.folded_review;
            c.changed = true;
        },
        .action => {
            for (list) |i| s.markReviewed(c, i);
            c.changed = true;
        },
        .none => {},
    }
    if (folded) return;
    for (list) |i| agentRow(s, c, i, st);
}

fn idle(s: *state.State, c: *ui.Context) void {
    var order: [model.max_agents]usize = undefined;
    const list = s.inStatus(.idle, &order);
    if (list.len == 0) return;
    const hit = kit.sectionHeader(c, "Idle", list.len, th.text_tertiary, s.folded_idle, null);
    if (hit == .fold) {
        s.folded_idle = !s.folded_idle;
        c.changed = true;
    }
    if (s.folded_idle) return;
    const shown = if (s.idle_all) list.len else @min(list.len, 5);
    for (list[0..shown]) |i| agentRow(s, c, i, .idle);
    if (shown < list.len) {
        const row = ui.div(c).row().wFull().h(kit.tap).px(Gap.gutter).itemsCenter();
        defer row.end();
        const more = c.print("{d} more idle", .{list.len - shown});
        const action = kit.textAction(c, more, th.accent_text);
        const hit_more = action.clicked();
        action.end();
        if (hit_more) {
            s.idle_all = true;
            c.changed = true;
        }
    }
}

/// One agent, one line: a status shape, what it is, and the time it last said
/// anything. The only words that are not its name are its repo, branch and
/// kind, because the shape already said the rest.
fn agentRow(s: *state.State, c: *ui.Context, i: usize, st: model.Status) void {
    const k = c.print("agent{d}", .{i});
    const row = kit.pressRow(c, k, kit.row_height);
    const lead = ui.div(c).size(32, 32).center();
    kit.statusGlyph(c, st, 20);
    lead.end();
    const col = ui.div(c).column().grow().gap(2).pl(Gap.md);
    ui.text(c, s.agents[i].name, tx.row);
    if (st == .needs_you and s.agents[i].question != null) {
        ui.text(c, s.agents[i].question.?.text, tx.secondary);
    } else {
        ui.text(c, where(s, c, i), tx.secondary);
    }
    col.end();
    ui.spacer(c);
    trailTime(s, c, i);
    kit.chevron(c);
    const hit = row.clicked();
    row.end();
    if (hit) s.openSession(c, i);
}

/// A question that was answered, kept for a moment: what it asked and what
/// was said back, quietly.
fn answeredRow(s: *state.State, c: *ui.Context, i: usize) void {
    const k = c.print("done{d}", .{i});
    const row = kit.pressRow(c, k, 56);
    const lead = ui.div(c).size(32, 32).center();
    kit.statusGlyph(c, .working, 20);
    lead.end();
    const col = ui.div(c).column().grow().gap(2).pl(Gap.md);
    ui.text(c, s.agents[i].name, .{ .size = 15, .weight = .medium, .line_height = 20, .truncate = .ellipsis, .color = th.text_secondary });
    if (s.chosen[i]) |answer| ui.text(c, answer, tx.secondary);
    col.end();
    ui.spacer(c);
    ui.icon(c, "checkmark", .{ .size = 14, .color = th.done });
    const hit = row.clicked();
    row.end();
    if (hit) s.openSession(c, i);
}

/// The one card: the agent that needs the person now, its question, and the
/// answers it accepts. Never more than one card on the board.
fn agentCard(s: *state.State, c: *ui.Context, i: usize) void {
    const holder = ui.div(c).wFull().px(Gap.gutter).pb(Gap.md);
    defer holder.end();
    const f = ui.motion.frame(c, .{
        .initial = .{ .y = 10, .opacity = 0 },
        .transition = .{ .spring = tm.arrival },
    });
    const card = kit.card(c).motion(f);

    // The head opens the session: the card says what the agent needs, the
    // session says what it did. Only the head, never the answers: a tap on a
    // chip must not also open a page.
    const top = kit.pressRow(c, c.print("card{d}", .{i}), 40);
    kit.statusGlyph(c, .needs_you, 20);
    const head = ui.div(c).column().grow().gap(2).pl(Gap.sm);
    ui.text(c, s.agents[i].name, tx.row);
    ui.text(c, where(s, c, i), tx.secondary);
    trailTime(s, c, i);
    head.end();
    const top_hit = top.clicked();
    top.end();
    if (top_hit) s.openSession(c, i);

    const q = s.agents[i].question orelse {
        card.end();
        return;
    };
    const wash = ui.div(c).column().wFull().bg(th.blockedWash()).rounded(Radius.sm).p(Gap.md).gap(6);
    ui.text(c, q.text, tx.prompt);
    ui.text(c, q.command, .{ .size = 13, .mono = true, .line_height = 18, .wrap = true, .ligatures = false, .color = th.text });
    wash.end();

    var standing: usize = 0;
    var primary = true;
    for (q.options) |opt| {
        if (opt.standing) {
            standing += 1;
            continue;
        }
        answerChip(s, c, i, opt, primary and !opt.negative, "card");
        if (!opt.negative) primary = false;
    }
    if (standing > 0) {
        const more = c.print("{d} more\u{2026}", .{standing});
        const act = kit.textAction(c, more, th.accent_text);
        const hit = act.clicked();
        act.end();
        if (hit) {
            s.sheet_agent = i;
            s.sheet = .answer;
            c.changed = true;
        }
    }
    card.end();
}

fn where(s: *const state.State, c: *ui.Context, i: usize) []const u8 {
    const a = s.agents[i];
    const m = s.machines[a.machine];
    return c.print("{s} · {s} · {s} · {s}", .{ a.repo, a.branch, a.kind, m.name });
}

fn trailTime(s: *const state.State, c: *ui.Context, i: usize) void {
    if (!s.show_times) return;
    ui.text(c, s.agents[i].since, .{ .size = 12, .weight = .medium, .line_height = 16, .tabular = true, .color = th.text_tertiary });
}

fn emptyFleet(c: *ui.Context) void {
    const box = ui.div(c).column().wFull().grow().center().gap(Gap.md).px(Gap.xxl);
    defer box.end();
    ui.icon(c, "terminal", .{ .size = theme.IconSize.hero, .color = th.text_tertiary });
    ui.text(c, "No agents yet", tx.title);
    ui.text(c, "Sessions started on your machines show up here, in the order they need you.", .{
        .size = 14.5,
        .line_height = 20,
        .wrap = true,
        .color = th.text_secondary,
    });
}

/// The card's answers are drawn by `answerChip`, which the sheet shares.
/// `where` separates the two sets of ids: the same option is on the card and
/// on the sheet, and a hold must not complete on both.
pub fn answerChip(s: *state.State, c: *ui.Context, i: usize, opt: model.Option, primary: bool, slot: []const u8) void {
    const hold_id = c.print("{s}/{d}/{s}", .{ slot, i, opt.key });
    const risky = (opt.risky or opt.standing) and s.hold_to_confirm;
    const holding = s.holdingIs(hold_id);
    const on_card = std.mem.eql(u8, slot, "card");
    const guard = on_card and s.now < s.armed_at;
    const f = ui.motion.frame(c, .{
        .press = .{
            .scale = 0.98,
            .background = if (primary) th.accentWashPressed() else th.press_tint,
        },
        .transition = .{ .spring = tm.press },
    });
    const bg: ui.Color = if (primary) th.accentWash() else if (opt.negative) th.bg else th.fill;
    const edge: ui.Color = if (risky and holding) th.armedEdge(th.blocked) else th.hairline;
    const chip = ui.div(c).row().itemsCenter().h(44).wFull().px(14).gap(Gap.sm)
        .bg(bg).rounded(Radius.sm).border(edge).control();
    if (guard and !holding) _ = chip.opacity(0.5);
    _ = chip.motion(f);

    if (opt.negative) ui.icon(c, "xmark", .{ .size = 13, .color = th.text_secondary });
    const label = if (holding) "Hold to confirm…" else opt.label;
    const tone: ui.Color = if (opt.negative) th.text_secondary else if (primary) th.accent_text else th.text;
    ui.text(c, label, .{ .size = 14.5, .weight = .semibold, .line_height = 18, .color = tone });
    ui.spacer(c);
    if (risky and !holding) ui.icon(c, "hand.raised", .{ .size = 13, .color = th.text_tertiary });
    if (opt.standing) ui.icon(c, "repeat", .{ .size = 13, .color = th.text_tertiary });

    const it = chip.interaction();
    if (it.pressed and risky) {
        if (!holding) s.holdStart(hold_id);
        s.held += c.frame_time;
        s.touched_at = s.now;
        c.changed = true;
        if (s.held >= 0.7) {
            s.holdClear();
            s.answer(c, i, opt);
        }
    } else {
        if (holding) s.holdClear();
        if (it.clicked and !risky and !guard) s.answer(c, i, opt);
    }
    chip.end();
}

test "the board reads its sections from the model" {
    var s: state.State = .{};
    var order: [model.max_agents]usize = undefined;
    const working = s.inStatus(.working, &order);
    try std.testing.expect(working.len == s.statusCount(.working));
    try std.testing.expect(s.attention() != null);
}
