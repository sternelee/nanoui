//! Machines: the computers this phone can reach, and what state each one is
//! in. Sessions live on them, so this is the fleet's other half.
const std = @import("std");
const ui = @import("nanoui").ui;
const model = @import("model.zig");
const theme = @import("theme.zig");
const kit = @import("kit.zig");
const state = @import("state.zig");
const live = @import("live.zig");

const th = theme.ink;
const tx = theme.tx;
const mn = theme.mn;
const Gap = theme.Gap;
const Radius = theme.Radius;
const Size = theme.IconSize;

pub fn view(s: *state.State, c: *ui.Context) void {
    const root = ui.div(c).column().wFull().hFull().bg(th.bg).safeArea();
    defer root.end();

    var bar = kit.pageBar(c, "Machines");
    bar.bar.end();
    if (bar.back) {
        s.screen = .board;
        c.changed = true;
    }

    const feed = ui.div(c).column().wFull().grow().scrollY().hideScrollBar();
    defer feed.end();

    const intro = ui.div(c).column().wFull().px(Gap.gutter).pb(Gap.md).gap(2);
    const online = c.print("{d} of {d} connected", .{ s.machinesOnline(), s.machines.len });
    ui.text(c, online, tx.secondary);
    intro.end();

    localCard(s, c);
    linkCard(s, c);

    for (s.machines, 0..) |m, i| {
        machineRow(s, c, i, m);
    }

    addRow(c);
    footer(c);
}

fn machineRow(s: *state.State, c: *ui.Context, i: usize, m: model.Machine) void {
    const k = c.print("machine{d}", .{i});
    const row = kit.pressRow(c, k, 68);
    defer row.end();

    const on = s.machines_on[i] and m.enabled;
    ui.icon(c, m.icon, .{ .size = Size.lead, .color = if (on) th.text_secondary else th.text_tertiary });
    const gap = ui.div(c).w(Gap.md);
    gap.end();

    const col = ui.div(c).column().grow().gap(1);
    ui.text(c, m.name, .{
        .size = tx.row.size,
        .weight = .medium,
        .line_height = 21,
        .truncate = .ellipsis,
        .color = if (m.enabled) th.text else th.text_secondary,
    });
    const n = s.agentsOn(i);
    const sub = if (!m.enabled)
        "Not tracked"
    else if (m.link == .offline)
        c.print("herdr {s} · last seen earlier", .{m.version})
    else if (n == 0)
        c.print("herdr {s} · no sessions", .{m.version})
    else
        c.print("herdr {s} · {d} sessions", .{ m.version, n });
    ui.text(c, sub, .{ .size = 13.5, .line_height = 18, .color = th.text_tertiary, .truncate = .ellipsis });
    col.end();

    kit.linkDot(c, if (m.enabled) m.link else .blocked, 8);
    kit.chevron(c);

    if (row.clicked()) {
        s.sheet_machine = i;
        s.sheet = .machine;
        c.changed = true;
    }
}

/// This machine itself: the app's own host, answered in process. It is the
/// one machine that is always there, and the proof that the protocol works
/// before any SSH is set up.
fn localCard(s: *state.State, c: *ui.Context) void {
    const snap = s.local.snapshot();
    const wrap = ui.div(c).column().wFull().px(Gap.gutter).pb(Gap.md).gap(Gap.sm);
    defer wrap.end();
    const card = kit.card(c);
    defer card.end();

    const head = ui.div(c).row().itemsCenter().wFull().gap(Gap.sm);
    defer head.end();
    kit.linkDot(c, switch (snap.phase) {
        .ready => .online,
        .failed => .blocked,
        .connecting => .connecting,
        else => .offline,
    }, 8);
    ui.text(c, "This Mac", .{ .size = 15, .weight = .semibold, .line_height = 20, .color = th.text });
    const tail = ui.div(c).grow();
    tail.end();
    ui.text(c, switch (snap.phase) {
        .ready => "local host",
        .failed => "failed",
        .connecting => "starting…",
        else => "idle",
    }, .{ .size = 11.5, .weight = .medium, .color = if (snap.phase == .ready) th.done else th.text_tertiary });

    switch (snap.phase) {
        .ready => {
            const facts = c.print("{d} entries · {d} routes · {s}", .{ snap.file_count, snap.routes, s.local_home });
            ui.text(c, facts, .{ .size = 12, .line_height = 16, .truncate = .ellipsis, .color = th.text_secondary });
            var i: usize = 0;
            while (i < snap.file_count and i < 6) : (i += 1) {
                const row = ui.div(c).row().itemsCenter().wFull().h(22).gap(Gap.xs);
                defer row.end();
                ui.icon(c, if (snap.file_dirs[i]) "folder" else "doc", .{ .size = 14, .color = th.text_tertiary });
                ui.text(c, snap.fileName(i), .{ .size = 12.5, .line_height = 17, .truncate = .ellipsis, .color = th.text_secondary });
            }
        },
        .failed => ui.text(c, snap.failure(), .{ .size = 13, .line_height = 18, .wrap = true, .color = th.danger_text }),
        else => ui.text(c, "The app's own host, answering in process.", .{ .size = 12.5, .line_height = 18, .color = th.text_tertiary }),
    }
}

/// What an actual connection found, or the way to make one. This is the card
/// that replaces belief with evidence: the host's own hello, its routes, and
/// the names of the files in the machine's home.
fn linkCard(s: *state.State, c: *ui.Context) void {
    const snap = s.link.snapshot();
    const wrap = ui.div(c).column().wFull().px(Gap.gutter).pb(Gap.md).gap(Gap.sm);
    defer wrap.end();

    if (snap.phase == .idle) {
        const row = connectRow(c);
        if (row) {
            s.sheet = .connect;
            c.changed = true;
        }
        return;
    }

    const card = kit.card(c);
    defer card.end();

    const head = ui.div(c).row().itemsCenter().wFull().gap(Gap.sm);
    kit.linkDot(c, switch (snap.phase) {
        .connecting => .connecting,
        .ready => .online,
        .failed => .blocked,
        else => .offline,
    }, 8);
    const title = switch (snap.phase) {
        .connecting => c.print("Connecting to {s}", .{snap.host()}),
        .ready => c.print("Live on {s}", .{snap.host()}),
        .failed => c.print("Could not reach {s}", .{snap.host()}),
        else => "Not connected",
    };
    ui.text(c, title, .{ .size = 15, .weight = .semibold, .line_height = 20, .color = th.text, .truncate = .ellipsis });
    const tail = ui.div(c).grow();
    tail.end();
    const again = kit.textAction(c, "Connect…", th.text_secondary);
    const retry = again.clicked();
    again.end();
    head.end();

    switch (snap.phase) {
        .failed => ui.text(c, snap.failure(), .{ .size = 13, .line_height = 18, .wrap = true, .color = th.danger_text }),
        .ready => {
            ui.text(c, snap.hello(), .{ .size = 11.5, .line_height = 15, .mono = true, .wrap = true, .color = th.text_secondary });
            const facts = c.print("{d} routes · {d} entries in the home", .{ snap.routes, snap.file_count });
            ui.text(c, facts, tx.secondary);
            var i: usize = 0;
            while (i < snap.file_count and i < 6) : (i += 1) {
                const row = ui.div(c).row().itemsCenter().wFull().h(22).gap(Gap.xs);
                defer row.end();
                ui.icon(c, if (snap.file_dirs[i]) "folder" else "doc", .{ .size = 14, .color = th.text_tertiary });
                ui.text(c, snap.fileName(i), .{ .size = 12.5, .line_height = 17, .truncate = .ellipsis, .color = th.text_secondary });
            }
        },
        .connecting => ui.text(c, "The link is being made: name, key exchange, hello.", .{
            .size = 12.5,
            .line_height = 18,
            .wrap = true,
            .color = th.text_tertiary,
        }),
        else => {},
    }

    if (retry) {
        s.sheet = .connect;
        c.changed = true;
    }
}

fn connectRow(c: *ui.Context) bool {
    const row = kit.pressRow(c, "connect", 52);
    defer row.end();
    ui.icon(c, "network", .{ .size = Size.row, .color = th.text_secondary });
    const col = ui.div(c).column().grow().gap(1);
    ui.text(c, "Connect to a machine", .{ .size = 14.5, .weight = .medium, .line_height = 19, .color = th.text });
    ui.text(c, "SSH, and the herdr host on the other end", .{ .size = 12.5, .line_height = 17, .color = th.text_tertiary, .truncate = .ellipsis });
    col.end();
    kit.chevron(c);
    return row.clicked();
}

/// Adding a machine pairs a computer's herdr host with this phone (upstream's
/// Add machine): a key, a host name, one connection per machine.
fn addRow(c: *ui.Context) void {
    const wrap = ui.div(c).wFull().px(Gap.gutter).py(Gap.sm);
    defer wrap.end();
    const row = ui.div(c).row().itemsCenter().h(52).wFull().px(14).gap(Gap.sm)
        .rounded(Radius.sm).border(th.control_border).dashed().control();
    defer row.end();
    ui.icon(c, "plus", .{ .size = Size.row, .color = th.text_secondary });
    ui.text(c, "Add machine", .{ .size = 14.5, .weight = .medium, .line_height = 18, .color = th.text_secondary });
}

fn footer(c: *ui.Context) void {
    const box = ui.div(c).column().wFull().px(Gap.gutter).pt(Gap.md).pb(Gap.xl).gap(Gap.xs);
    defer box.end();
    ui.text(c, "herdr host runs on each machine. The phone connects to it over SSH, one connection per machine, and nothing goes through a relay.", .{
        .size = 13.5,
        .line_height = 20,
        .wrap = true,
        .color = th.text_tertiary,
    });
}
