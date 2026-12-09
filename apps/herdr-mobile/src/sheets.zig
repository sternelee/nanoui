//! The sheets: answers, new sessions, one machine, one session, and what this
//! build is. Each is a panel over the screen it belongs to, never a page.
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
const Size = theme.IconSize;

pub fn view(s: *state.State, c: *ui.Context) void {
    switch (s.sheet) {
        .none, .all_answers, .appearance => {},
        .answer => kit.sheet(c, s, "Answer", s, drawAnswer),
        .new_session => kit.sheet(c, s, "New session", s, drawNewSession),
        .machine => {
            const i = s.sheet_machine;
            if (i >= s.machines.len) return;
            kit.sheet(c, s, s.machines[i].name, s, drawMachine);
        },
        .session_menu => kit.sheet(c, s, "Session", s, drawSessionMenu),
        .about => kit.sheet(c, s, "How it works", s, drawAbout),
        .connect => {
            s.seedConnect(c);
            kit.sheet(c, s, "A new machine", s, drawConnect);
        },
    }
}

/// Every answer the agent offered, the standing grants last, and a line for
/// words of the person's own. The sheet exists because the card cannot hold
/// both a question and six answers on a phone.
fn drawAnswer(s: *state.State, c: *ui.Context) void {
    const i = s.sheet_agent;
    if (i >= s.count) return;
    const q = s.agents[i].question orelse return;

    ui.text(c, q.text, .{ .size = 14.5, .line_height = 20, .wrap = true, .color = th.text_secondary });
    const cmd = ui.div(c).wFull().bg(th.fill).rounded(Radius.sm).px(12).py(8);
    ui.text(c, q.command, mn.input);
    cmd.end();

    var primary = true;
    for (q.options) |opt| {
        board.answerChip(s, c, i, opt, primary and !opt.negative, "sheet");
        if (!opt.negative and !opt.standing) primary = false;
    }

    const note = ui.div(c).row().itemsCenter().wFull().bg(th.fill).rounded(Radius.sm)
        .px(Gap.md).py(Gap.sm).minH(44);
    _ = ui.textField(c, &s.note, .{
        .placeholder = "Or say it in your own words",
        .width = .fill,
        .size = 14,
        .line_height = 19,
        .multiline = true,
        .max_lines = 4,
        .bare = true,
        .color = th.text,
        .placeholder_color = th.text_tertiary,
        .caret_color = th.accent,
    });
    note.end();

    const has_note = s.note.text().len > 0;
    if (kit.primaryButton(c, "Send answer")) {
        if (has_note) s.answerNote(c, i) else if (q.options.len > 0) {
            var first = q.options[0];
            for (q.options) |opt| {
                if (!opt.negative and !opt.standing and !opt.risky) {
                    first = opt;
                    break;
                }
            }
            s.answer(c, i, first);
        }
    }
}

/// A new session is a name, a machine, and the machine's own working copy:
/// herdr host makes the worktree, so this asks for nothing else.
fn drawNewSession(s: *state.State, c: *ui.Context) void {
    label(c, "What is it working on?");
    const field = ui.div(c).row().itemsCenter().wFull().bg(th.fill).rounded(Radius.sm)
        .px(Gap.md).minH(44);
    _ = ui.textField(c, &s.name, .{
        .placeholder = "The task, in a line",
        .width = .fill,
        .size = 15,
        .line_height = 20,
        .bare = true,
        .select_all_on_focus = true,
        .color = th.text,
        .placeholder_color = th.text_tertiary,
        .caret_color = th.accent,
    });
    field.end();

    label(c, "Machine");
    for (s.machines, 0..) |m, i| {
        if (!m.enabled or !s.machines_on[i]) continue;
        machineChoice(s, c, i, m);
    }

    const ready = s.name.text().len > 0;
    if (kit.primaryButton(c, if (ready) "Start session" else "Name the session")) {
        s.createSession(c);
    }
    ui.text(c, "The agent picks its own branch on that machine. Nothing here runs on this phone.", .{
        .size = 12.5,
        .line_height = 17,
        .wrap = true,
        .color = th.text_tertiary,
    });
}

fn machineChoice(s: *state.State, c: *ui.Context, i: usize, m: model.Machine) void {
    const chosen = s.sheet_machine == i;
    const k = c.print("pick-machine{d}", .{i});
    const row = ui.div(c).row().itemsCenter().h(46).wFull().px(10).gap(Gap.sm)
        .rounded(Radius.sm).bg(if (chosen) th.accentWash() else th.bg).control();
    ui.icon(c, if (chosen) "checkmark" else "minus", .{
        .size = 14,
        .color = if (chosen) th.accent_text else th.text_tertiary,
    });
    ui.text(c, m.name, .{
        .size = 15,
        .line_height = 20,
        .color = if (chosen) th.text else th.text_secondary,
    });
    ui.spacer(c);
    kit.linkDot(c, m.link, 7);
    const it = row.interaction();
    if (it.clicked) {
        s.sheet_machine = i;
        c.changed = true;
    }
    row.end();
    _ = k;
}

/// One machine: how it is connected, what herdr it runs, and the two things
/// worth doing to it from a phone.
fn drawMachine(s: *state.State, c: *ui.Context) void {
    const i = s.sheet_machine;
    if (i >= s.machines.len) return;
    const m = s.machines[i];

    const line = ui.div(c).row().itemsCenter().wFull().gap(Gap.sm).minH(28);
    kit.linkDot(c, if (m.enabled) m.link else .blocked, 9);
    ui.text(c, m.link.label(), .{ .size = 14, .line_height = 19, .color = th.text_secondary });
    ui.spacer(c);
    const v = c.print("herdr {s}", .{m.version});
    ui.text(c, v, mn.small);
    line.end();

    const agents = s.agentsOn(i);
    const counts = if (agents == 0) "No sessions right now" else c.print("{d} sessions", .{agents});
    ui.text(c, counts, .{ .size = 13.5, .line_height = 18, .color = th.text_tertiary });

    if (kit.switchRow(c, "Track this machine", &s.machines_on[i])) {
        s.notify(c, "{s} {s}", .{ m.name, if (s.machines_on[i]) "tracked" else "not tracked" });
    }
    if (kit.holdButton(c, s, "machine/restart", "Restart herdr host", false)) {
        s.notify(c, "Restarting herdr on {s}", .{m.name});
    }
    if (kit.holdButton(c, s, "machine/forget", "Forget this machine", true)) {
        s.machines_on[i] = false;
        s.sheet = .none;
        s.notify(c, "Forgot {s}", .{m.name});
    }
}

/// What can be done to one session. Deleting it is a hold, because it ends an
/// agent's work rather than closing a window.
fn drawSessionMenu(s: *state.State, c: *ui.Context) void {
    const i = s.sheet_agent;
    if (i >= s.count) return;
    const a = s.agents[i];

    if (actionRow(c, "menu/open", "arrow.right.square", "Open session", th.text)) {
        s.openSession(c, i);
    }
    if (a.status == .to_review) {
        if (actionRow(c, "menu/reviewed", "checkmark.circle.fill", "Mark reviewed", th.text)) {
            s.markReviewed(c, i);
            s.sheet = .none;
            c.changed = true;
        }
    }
    if (a.status == .working or a.status == .needs_you) {
        if (actionRow(c, "menu/stop", "square", "Stop the agent", th.text)) {
            s.agents[i].status = .idle;
            s.agents[i].since = "now";
            s.agents[i].question = null;
            s.sheet = .none;
            s.notify(c, "Stopped {s}", .{a.name});
        }
    }
    if (kit.holdButton(c, s, "menu/delete", "Delete session", true)) {
        s.forgetAgent(c, i);
        c.changed = true;
    }
}

fn actionRow(c: *ui.Context, id: []const u8, icon: []const u8, name: []const u8, tone: ui.Color) bool {
    const row = kit.pressRow(c, id, 52);
    ui.icon(c, icon, .{ .size = Size.row, .color = tone });
    const gap = ui.div(c).w(Gap.md);
    gap.end();
    const title = ui.div(c).grow().h(20);
    ui.text(c, name, .{ .size = 15, .line_height = 20, .color = tone });
    title.end();
    const hit = row.clicked();
    row.end();
    return hit;
}

/// The real thing: an address, a login, a key on this phone and the command
/// the machine runs. Pressing Connect starts the link on a worker thread.
fn drawConnect(s: *state.State, c: *ui.Context) void {
    label(c, "Address");
    connectField(c, &s.addr, "127.0.0.1:2222");
    label(c, "Login");
    connectField(c, &s.login, "you");
    label(c, "Key on this phone");
    connectField(c, &s.key_path, "~/.ssh/id_ed25519");
    label(c, "Command on the machine");
    connectField(c, &s.host_cmd, "herdr-host serve");

    const hint = c.print("The host runs in the SSH session itself: nothing listens, and it is gone when the link closes.", .{});
    ui.text(c, hint, .{ .size = 12.5, .line_height = 18, .wrap = true, .color = th.text_tertiary });

    const started = kit.primaryButton(c, "Connect");
    if (!started) return;
    const target = s.connectTarget();
    s.link.start(.{
        .host = target.host,
        .port = target.port,
        .user = s.login.text(),
        .key_path = s.key_path.text(),
        .command = s.host_cmd.text(),
    }) catch |err| {
        s.notify(c, "Could not start: {t}", .{err});
        return;
    };
    s.sheet = .none;
    s.screen = .machines;
    s.notify(c, "Connecting to {s}…", .{target.host});
}

fn connectField(c: *ui.Context, buffer: *ui.TextBuffer, hint: []const u8) void {
    const box = ui.div(c).row().itemsCenter().wFull().h(44).px(12).rounded(Radius.sm)
        .bg(th.fill).border(th.hairline);
    defer box.end();
    _ = ui.textField(c, buffer, .{ .placeholder = hint, .width = .fill, .size = 15, .bare = true, .color = th.text });
}

fn label(c: *ui.Context, text: []const u8) void {
    const box = ui.div(c).wFull().pt(Gap.xs);
    defer box.end();
    ui.text(c, text, .{ .size = 12, .weight = .semibold, .line_height = 16, .color = th.text_tertiary });
}

/// The architecture, in the app: it explains why there is no account, no
/// relay and no sync button.
fn drawAbout(_: *state.State, c: *ui.Context) void {
    para(c, "herdr puts coding agents on the machines that hold your code, and gives them one screen on your phone.");
    para(c, "Each machine runs `herdr host`. The phone opens one SSH connection per machine and the host carries every stream over it: sessions, events, files, ports. Nothing goes through a relay, and there is no account to make.");
    para(c, "A session is an agent speaking ACP. herdr keeps a small keeper on the machine so an agent survives a dropped link, and so the board is right the moment the app opens.");
    para(c, "The transport is here: an SSH client written in Zig, and the host's own frames on top of it. The fleet on the board is still a demonstration until a machine answers; connect one from Machines and the card there is what it really said.");
    const v = c.print("herdr-mobile 0.1.0 · nanoui", .{});
    ui.text(c, v, mn.small);
}

fn para(c: *ui.Context, text: []const u8) void {
    ui.text(c, text, .{ .size = 14.5, .line_height = 21, .wrap = true, .color = th.text_secondary });
    const gap = ui.div(c).h(Gap.sm);
    gap.end();
}

test "the sheet view is quiet when nothing is open" {
    var s: state.State = .{};
    try std.testing.expectEqual(state.Sheet.none, s.sheet);
    s.deinit();
}
