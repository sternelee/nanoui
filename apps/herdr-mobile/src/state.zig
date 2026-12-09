//! The app's one mutable core: what the screens draw, and what a tap changes.
//!
//! Views are pure functions of this state (`View`), so a change means setting
//! a field and letting the frame rebuild (`c.changed`). Time is read from the
//! frame (`s.now`), never from a clock here, so tests are deterministic.
const std = @import("std");
const ui = @import("nanoui").ui;
const model = @import("model.zig");

/// Which page is up. The board is the app; the rest are pushed over it and
/// come back with a back arrow (upstream has no tab bar).
pub const Screen = enum { board, machines, settings, session };

/// A sheet over the page it belongs to.
pub const Sheet = enum { none, answer, all_answers, new_session, machine, session_menu, appearance, about, connect };

pub const Appearance = enum {
    system,
    dark,
    light,

    pub fn label(a: Appearance) []const u8 {
        return switch (a) {
            .system => "System",
            .dark => "Dark",
            .light => "Light",
        };
    }
};

pub const State = struct {
    // The fleet. A transport fills it (one connection per machine, herdr's
    // panes and ACP sessions); until then it is the demonstration fleet.
    agents: [model.max_agents]model.Agent = blk: {
        var a: [model.max_agents]model.Agent = undefined;
        for (&a, 0..) |*slot, i| slot.* = if (i < model.demo_agents.len) model.demo_agents[i] else blank_agent;
        break :blk a;
    },
    count: usize = model.demo_agents.len,
    machines: [model.max_machines]model.Machine = model.machines,
    machines_on: [model.max_machines]bool = [_]bool{ true, true, true, false },

    // Where we are.
    screen: Screen = .board,
    open_agent: usize = 0,
    sheet: Sheet = .none,
    sheet_agent: usize = 0,
    sheet_machine: usize = 0,

    // What the board folds. Needs you never folds; idle starts folded, as
    // upstream's board does once there are more than five idle agents.
    folded_working: bool = false,
    folded_review: bool = false,
    folded_idle: bool = true,
    idle_all: bool = false,
    search_open: bool = false,

    // Answers given, in the app's memory for this run.
    chosen: [model.max_agents]?[]const u8 = @splat(null),
    answered_at: [model.max_agents]f64 = @splat(0),
    /// The control a finger is holding ("<where>/<agent>/<key>"), and how far
    /// the hold got (0-1). The name lives in a fixed buffer: a frame's own
    /// strings do not outlive the frame, and a hold spans frames.
    holding: [64]u8 = @splat(0),
    holding_len: usize = 0,
    held: f32 = 0,
    /// When the answers on the open card became touchable: an answer that
    /// arrived under a moving thumb waits 450 ms (upstream's tap guard).
    armed_at: f64 = 0,
    /// The agent the board's card is showing, so a new one can arm itself.
    card_agent: ?usize = null,
    /// The last time the person touched the card: a held chip that sees no
    /// movement for a moment can still be released (the finger is down).
    touched_at: f64 = -100,

    // Text the person is typing. nanoui's own buffer keeps the caret, the
    // selection, composition and the phone's keyboard working: a chat
    // composer is the one place not to hand-roll one.
    draft: ui.TextBuffer = .{},
    note: ui.TextBuffer = .{},
    name: ui.TextBuffer = .{},
    search: ui.TextBuffer = .{},
    /// The fields of the connect sheet: a machine's address, the login, the
    /// key on this phone and the command that starts the host there.
    addr: ui.TextBuffer = .{},
    login: ui.TextBuffer = .{},
    key_path: ui.TextBuffer = .{},
    host_cmd: ui.TextBuffer = .{},
    /// Whether the window is wide enough for the sidebar (`shell.wide_at`),
    /// which the pages keep their content centred in.
    wide: bool = false,
    /// The one remote link, and what it last found.
    link: @import("live.zig").Link = .{},
    /// This machine itself: a host in the app's own process, connected at
    /// startup, so the app opens with one machine it can actually see.
    local: @import("live.zig").Link = .{},
    local_home: []const u8 = "/",
    local_home_buf: [256]u8 = @splat(0),
    /// Filled on the sheet's first open, then left to the person.
    connect_seeded: bool = false,
    /// Who this phone logs in as, taken from the environment at start.
    user: []const u8 = "root",
    user_buf: [64]u8 = @splat(0),
    /// What the connect sheet starts from: the environment may name a
    /// machine to try (a test bed, a machine set up by hand), and the fields
    /// stay editable either way.
    seed_addr: [128]u8 = @splat(0),
    seed_addr_len: usize = 0,
    seed_key: [256]u8 = @splat(0),
    seed_key_len: usize = 0,
    seed_cmd: [256]u8 = @splat(0),
    seed_cmd_len: usize = 0,
    /// The last message the person sent in an agent's session, per agent
    /// (one slot: this slice keeps the newest).
    sent: [model.max_agents][200]u8 = @splat(@splat(0)),
    sent_len: [model.max_agents]usize = @splat(0),
    /// Session names made here, in the app's own memory (a frame's strings
    /// die with the frame).
    names: [model.max_agents][120]u8 = @splat(@splat(0)),
    names_len: [model.max_agents]usize = @splat(0),
    /// Work rows the person unfolded, by agent.
    opened: [model.max_agents]bool = @splat(false),
    /// A free-form answer typed on the answer sheet, copied out of the frame
    /// arena so it outlives the frame that made it.
    custom: [model.max_agents][200]u8 = @splat(@splat(0)),
    custom_len: [model.max_agents]usize = @splat(0),

    // What the app does, as the person set it.
    hold_to_confirm: bool = true,
    confirm_risky: bool = true,
    haptics: bool = true,
    digest: bool = false,
    show_times: bool = true,
    appearance: Appearance = .dark,

    // The transient message lane.
    toast: [160]u8 = @splat(0),
    toast_len: usize = 0,
    toast_at: f64 = -100,

    /// This frame's clock, put there by the root view.
    now: f64 = 0,
    reduce_motion: bool = false,
    const blank_agent: model.Agent = .{
        .name = "",
        .repo = "",
        .branch = "",
        .kind = "",
        .machine = 0,
        .status = .offline,
        .since = "",
    };

    // -- Reading the fleet ------------------------------------------------

    pub fn live(s: *const State, i: usize) bool {
        return s.machines_on[s.agents[i].machine] and s.machines[s.agents[i].machine].link != .offline;
    }

    /// The agents in this state, newest first, written into `out`. The demo
    /// fleet is already in that order; a transport sorts as it fills.
    pub fn inStatus(s: *const State, st: model.Status, out: []usize) []usize {
        var n: usize = 0;
        for (0..s.count) |i| {
            if (s.agents[i].status != st) continue;
            out[n] = i;
            n += 1;
        }
        return out[0..n];
    }

    pub fn statusCount(s: *const State, st: model.Status) usize {
        var n: usize = 0;
        for (0..s.count) |i| {
            if (s.agents[i].status == st) n += 1;
        }
        return n;
    }

    pub fn machinesOnline(s: *const State) usize {
        var n: usize = 0;
        for (s.machines, s.machines_on) |m, on| {
            if (on and m.link != .offline) n += 1;
        }
        return n;
    }

    /// Whether a finger is holding `id`, and the bookkeeping a hold needs:
    /// the name lives in a fixed buffer so it survives the frame that made it.
    pub fn holdingIs(s: *const State, id: []const u8) bool {
        return std.mem.eql(u8, s.holding[0..s.holding_len], id);
    }

    pub fn holdStart(s: *State, id: []const u8) void {
        const n = @min(id.len, s.holding.len);
        @memcpy(s.holding[0..n], id[0..n]);
        s.holding_len = n;
        s.held = 0;
    }

    pub fn holdClear(s: *State) void {
        s.holding_len = 0;
        s.held = 0;
    }

    /// How many sessions a machine holds, off or not (its last snapshot).
    pub fn agentsOn(s: *const State, m: usize) usize {
        var n: usize = 0;
        for (0..s.count) |i| {
            if (s.agents[i].machine == m) n += 1;
        }
        return n;
    }

    pub fn machinesKnown(s: *const State) usize {
        var n: usize = 0;
        for (s.machines, s.machines_on) |_, on| {
            if (on) n += 1;
        }
        return n;
    }

    /// An agent answered in the last few seconds: the board keeps its row in
    /// a quiet "Recently answered" section until it settles into Working.
    pub fn answeredRecently(s: *const State, i: usize) bool {
        return s.chosen[i] != null and s.now - s.answered_at[i] < 8;
    }

    /// The first agent that can be answered right now: the card on Needs you.
    pub fn attention(s: *const State) ?usize {
        for (0..s.count) |i| {
            if (s.agents[i].status == .needs_you and s.agents[i].question != null and s.live(i) and !s.answeredRecently(i)) return i;
        }
        return null;
    }

    // -- Changing it ------------------------------------------------------

    /// Answers agent `i` with `opt`: the agent resumes, the words stay on the
    /// board for a moment, and the message lane says what was sent.
    pub fn answer(s: *State, c: ?*ui.Context, i: usize, opt: model.Option) void {
        if (i >= s.count) return;
        s.chosen[i] = opt.label;
        s.answered_at[i] = s.now;
        s.agents[i].status = .working;
        s.agents[i].since = "now";
        s.holdClear();
        if (i == s.sheet_agent and s.sheet == .answer) s.sheet = .none;
        s.notify(c, "Sent {s}", .{opt.label});
    }

    /// "Answer one by one": every request still waiting goes, in order, with
    /// the first answer that is not a standing grant (upstream's session bar).
    pub fn answerRest(s: *State, c: ?*ui.Context) usize {
        var n: usize = 0;
        for (0..s.count) |i| {
            if (s.agents[i].status != .needs_you or s.answeredRecently(i)) continue;
            const q = s.agents[i].question orelse continue;
            for (q.options) |opt| {
                if (opt.standing or opt.risky) continue;
                s.chosen[i] = opt.label;
                s.answered_at[i] = s.now;
                s.agents[i].status = .working;
                s.agents[i].since = "now";
                n += 1;
                break;
            }
        }
        if (n > 0) s.notify(c, "Answered {d} requests", .{n});
        return n;
    }

    pub fn markReviewed(s: *State, c: ?*ui.Context, i: usize) void {
        if (i >= s.count) return;
        s.agents[i].reviewed = true;
        s.agents[i].status = .idle;
        s.agents[i].since = "now";
        s.notify(c, "Marked \"{s}\" reviewed", .{s.agents[i].name});
    }

    /// Answers with words the person typed, kept in this app's own buffer
    /// (the frame's strings do not outlive a frame).
    pub fn answerNote(s: *State, c: ?*ui.Context, i: usize) void {
        if (i >= s.count) return;
        const text = s.note.text();
        if (text.len == 0) return;
        const n = @min(text.len, s.custom[i].len);
        @memcpy(s.custom[i][0..n], text[0..n]);
        s.custom_len[i] = n;
        s.answer(c, i, .{ .key = "note", .label = s.custom[i][0..n] });
        s.blankDraft();
    }

    /// Takes an agent off the fleet: its session is deleted on its machine.
    pub fn forgetAgent(s: *State, c: ?*ui.Context, i: usize) void {
        if (i >= s.count) return;
        const name: []const u8 = s.agents[i].name;
        var k = i;
        while (k + 1 < s.count) : (k += 1) {
            s.agents[k] = s.agents[k + 1];
            s.chosen[k] = s.chosen[k + 1];
            s.answered_at[k] = s.answered_at[k + 1];
            s.sent_len[k] = s.sent_len[k + 1];
            s.opened[k] = s.opened[k + 1];
            s.custom_len[k] = s.custom_len[k + 1];
        }
        s.count -= 1;
        s.agents[s.count] = blank_agent;
        s.chosen[s.count] = null;
        s.sent_len[s.count] = 0;
        s.custom_len[s.count] = 0;
        s.opened[s.count] = false;
        s.card_agent = null;
        s.sheet = .none;
        s.screen = .board;
        s.notify(c, "Deleted \"{s}\"", .{name});
    }

    /// Opens the answer sheet for agent `i`, starting from its first answer.
    pub fn answerWithNote(s: *State, c: ?*ui.Context, i: usize) void {
        if (i >= s.count) return;
        s.sheet_agent = i;
        s.blankDraft();
        s.sheet = .answer;
        if (c) |ctx| ctx.changed = true;
    }

    pub fn blankDraft(s: *State) void {
        s.draft.set("");
        s.note.set("");
    }

    pub fn draftText(s: *const State) []const u8 {
        return s.draft.text();
    }

    pub fn noteText(s: *const State) []const u8 {
        return s.note.text();
    }

    pub fn nameText(s: *const State) []const u8 {
        return s.name.text();
    }

    pub fn blankName(s: *State) void {
        s.name.set("");
    }

    /// Releases the text the fields hold. Call it when the app stops.
    /// The connect sheet's fields, seeded once with what this phone would try
    /// first: this machine, the usual port, the key's usual place.
    /// Starts this machine's own host, once. The call is cheap and the answer
    /// is read from the frame; nothing is asked of the person.
    pub fn startLocal(s: *State) void {
        if (s.local.busy()) return;
        s.local.log = s.link.log;
        s.local.start(.{ .kind = .local, .host = "This Mac", .home = s.local_home }) catch {};
    }

    /// The login for this phone, from the environment the app started with.
    /// `Environ.getPosix` is unimplemented on Windows, so this reads through
    /// the allocator, which every platform has.
    pub fn takeUser(s: *State, environ: std.process.Environ, gpa: std.mem.Allocator) void {
        s.link.log = env(environ, gpa, "HERDR_LINK_LOG") != null;
        if (env(environ, gpa, "USER")) |who| {
            defer gpa.free(who);
            s.setUser(who);
        }
        if (env(environ, gpa, "HOME")) |home| {
            defer gpa.free(home);
            const n = @min(home.len, s.local_home_buf.len);
            @memcpy(s.local_home_buf[0..n], home[0..n]);
            s.local_home = s.local_home_buf[0..n];
        }
        seed(s, &s.seed_addr, &s.seed_addr_len, environ, gpa, "HERDR_MACHINE_ADDRESS");
        seed(s, &s.seed_key, &s.seed_key_len, environ, gpa, "HERDR_MACHINE_KEY");
        seed(s, &s.seed_cmd, &s.seed_cmd_len, environ, gpa, "HERDR_MACHINE_COMMAND");
    }

    fn env(environ: std.process.Environ, gpa: std.mem.Allocator, key: []const u8) ?[]u8 {
        return std.process.Environ.getAlloc(environ, gpa, key) catch null;
    }

    fn setUser(s: *State, who: []const u8) void {
        const n = @min(who.len, s.user_buf.len);
        @memcpy(s.user_buf[0..n], who[0..n]);
        s.user = s.user_buf[0..n];
    }

    fn seed(
        s: *State,
        dest: []u8,
        len: *usize,
        environ: std.process.Environ,
        gpa: std.mem.Allocator,
        key: []const u8,
    ) void {
        _ = s;
        const text = env(environ, gpa, key) orelse return;
        defer gpa.free(text);
        const n = @min(text.len, dest.len);
        @memcpy(dest[0..n], text[0..n]);
        len.* = n;
    }

    pub fn seedConnect(s: *State, c: *ui.Context) void {
        if (s.connect_seeded) return;
        s.connect_seeded = true;
        s.addr.set(if (s.seed_addr_len != 0) s.seed_addr[0..s.seed_addr_len] else "127.0.0.1:2222");
        s.login.set(s.user);
        s.key_path.set(if (s.seed_key_len != 0) s.seed_key[0..s.seed_key_len] else "~/.ssh/id_ed25519");
        s.host_cmd.set(if (s.seed_cmd_len != 0) s.seed_cmd[0..s.seed_cmd_len] else "~/.herdr-mobile/bin/herdr-host-0.9.5 serve");
        _ = c;
    }

    /// What the fields say, split into an address and a port.
    pub fn connectTarget(s: *State) struct { host: []const u8, port: u16 } {
        const text = s.addr.text();
        if (std.mem.lastIndexOfScalar(u8, text, ':')) |at| {
            const port = std.fmt.parseInt(u16, text[at + 1 ..], 10) catch 22;
            return .{ .host = text[0..at], .port = port };
        }
        return .{ .host = text, .port = 22 };
    }

    pub fn deinit(s: *State) void {
        s.draft.deinit();
        s.note.deinit();
        s.name.deinit();
        s.search.deinit();
        s.addr.deinit();
        s.login.deinit();
        s.key_path.deinit();
        s.host_cmd.deinit();
    }

    /// Opens an agent's session over the board.
    pub fn openSession(s: *State, c: ?*ui.Context, i: usize) void {
        if (i >= s.count) return;
        s.open_agent = i;
        s.screen = .session;
        s.blankDraft();
        if (c) |ctx| ctx.changed = true;
    }

    /// A new agent session on a machine: herdr's `create` flow, without the
    /// worktree question (this slice has no git yet). The name is copied into
    /// the app's own buffer: a frame's strings do not outlive the frame, and
    /// a session's name lives as long as the session does.
    pub fn createSession(s: *State, c: ?*ui.Context) void {
        const title = s.name.text();
        if (title.len == 0) {
            s.notify(c, "Give the session a name", .{});
            return;
        }
        if (s.count >= model.max_agents) {
            s.notify(c, "The fleet is full", .{});
            return;
        }
        const i = s.count;
        const n = @min(title.len, s.names[i].len);
        @memcpy(s.names[i][0..n], title[0..n]);
        s.names_len[i] = n;
        const m = if (s.sheet_machine < s.machines.len) s.sheet_machine else 0;
        s.agents[i] = .{
            .name = s.names[i][0..n],
            .repo = "herdr-mobile",
            .branch = "new",
            .kind = "omp",
            .machine = m,
            .status = .working,
            .since = "now",
        };
        s.count += 1;
        s.blankName();
        s.sheet = .none;
        s.screen = .session;
        s.open_agent = i;
        s.notify(c, "Started on {s}", .{s.machines[m].name});
    }

    pub fn machineOn(s: *const State, i: usize) bool {
        return s.machines_on[i] and s.machines[i].enabled;
    }

    // -- The message lane -------------------------------------------------

    /// A transient message, drawn by whichever screen is up. It says what
    /// the app just did, and can be taken back while it shows ("Undo").
    /// Says something for a moment. `c` is null in tests where no frame is
    /// being built: the message is formatted into a scratch buffer instead.
    pub fn notify(s: *State, c: ?*ui.Context, comptime fmt: []const u8, args: anytype) void {
        var scratch: [160]u8 = undefined;
        const text = if (c) |ctx| ctx.print(fmt, args) else std.fmt.bufPrint(&scratch, fmt, args) catch return;
        const n = @min(text.len, s.toast.len);
        @memcpy(s.toast[0..n], text[0..n]);
        s.toast_len = n;
        s.toast_at = s.now;
        if (c) |ctx| ctx.changed = true;
    }

    pub fn toastText(s: *const State) []const u8 {
        return s.toast[0..s.toast_len];
    }

    /// Whether the message lane has something to show: 3 s, the time a
    /// message needs to be read once.
    pub fn toastUp(s: *const State) bool {
        return s.toast_len > 0 and s.now - s.toast_at < 3.2;
    }
};

test "answering an agent takes it off Needs you" {
    var s: State = .{};
    s.now = 10;
    const i = s.attention().?;
    const q = s.agents[i].question.?;
    // Answer without a Context: the fields the answer sets, not the toast.
    s.chosen[i] = q.options[0].label;
    s.answered_at[i] = s.now;
    s.agents[i].status = .working;
    try std.testing.expect(s.attention() != i);
    try std.testing.expect(s.answeredRecently(i));
    s.now = 30;
    try std.testing.expect(!s.answeredRecently(i));
}

test "the fleet's counts add up to its agents" {
    var s: State = .{};
    var total: usize = 0;
    for (std.enums.values(model.Status)) |st| total += s.statusCount(st);
    try std.testing.expectEqual(s.count, total);
    try std.testing.expect(s.attention() != null);
}

test "machines that are off have no live agents" {
    var s: State = .{};
    for (0..s.count) |i| {
        if (!s.machineOn(s.agents[i].machine)) try std.testing.expect(!s.live(i));
    }
}
