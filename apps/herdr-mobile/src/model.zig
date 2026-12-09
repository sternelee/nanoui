//! What the app shows: the fleet, read the way herdr mobile reads it —
//! terminal agents (herdr panes) and agent sessions side by side, grouped by
//! status, each with the machine it runs on.
//!
//! This first slice carries a demonstration fleet in the shapes the real
//! transport will fill (`docs/ARCHITECTURE.md`: one `MachineConnection` per
//! machine, panes through herdr's API, sessions through ACP). The model is the
//! contract the screens draw from; nothing here knows how it is fetched.
const std = @import("std");

pub const Status = enum {
    /// Waiting on the person: a permission request or a question.
    needs_you,
    /// The agent is running.
    working,
    /// Finished and not reviewed yet.
    to_review,
    /// Nothing asked, nothing running.
    idle,
    /// Its machine cannot be reached, so it is listed from the last snapshot.
    offline,

    /// The words a screen reader hears and a section header carries, except
    /// Needs you, which says its count in the status line instead.
    pub fn label(s: Status) []const u8 {
        return switch (s) {
            .needs_you => "Needs you",
            .working => "Working",
            .to_review => "To review",
            .idle => "Idle",
            .offline => "Offline",
        };
    }

    /// The status shape's colour. Readable without it, which is why the shape
    /// carries the state too (`kit.glyph`).
    pub fn color(s: Status) u32 {
        return switch (s) {
            .needs_you => 0xF2994A, // Ds.blocked
            .working => 0xF2C94C, // Ds.working
            .to_review => 0x4CB782, // Ds.done
            .idle => 0x6A6D75, // Ds.textTertiary
            .offline => 0x6A6D75,
        };
    }
};

/// A machine's link: the shape of its dot, never a word at rest.
pub const Link = enum {
    online,
    connecting,
    blocked,
    offline,

    pub fn label(l: Link) []const u8 {
        return switch (l) {
            .online => "online",
            .connecting => "connecting",
            .blocked => "needs you",
            .offline => "offline",
        };
    }
};

pub const Machine = struct {
    name: []const u8,
    /// `ui.icon`'s name: a desktop, a laptop, a server.
    icon: []const u8,
    link: Link,
    /// herdr's version on it, read from the socket.
    version: []const u8,
    agents: usize,
    /// Switched off in the app: neither a problem nor online.
    enabled: bool = true,
};

/// One answer an agent offers. The agent's own words, number included.
pub const Option = struct {
    key: []const u8,
    label: []const u8,
    /// A decline: drawn quiet and after the assents, with a leading cross, so
    /// `3. No` never reads as one more yes.
    negative: bool = false,
    /// Outlives the answer ("don't ask again", "always allow"): it always
    /// needs a hold, and waits behind `more` on the card.
    standing: bool = false,
    /// Pushes to a remote, deletes, or sends: held, not tapped.
    risky: bool = false,
};

/// What an agent waits on.
pub const Question = struct {
    /// The agent's question, one line or two.
    text: []const u8,
    /// What it asks to run or touch: the largest text on the wash.
    command: []const u8,
    options: []const Option,
};

/// A folded part of a transcript: a command run, a file edited.
pub const Work = struct {
    /// `Ran 3 commands`, `Edited 2 files`, `Read 4 files`.
    title: []const u8,
    /// The first thing it did, in mono, one line.
    detail: []const u8,
    /// Its own output, the last two lines, quiet.
    tail: []const []const u8 = &.{},
};

/// One row of an agent session's transcript.
pub const Turn = union(enum) {
    /// What the person sent.
    you: []const u8,
    /// What the agent said, in prose.
    said: []const u8,
    /// Work folded to one row.
    worked: Work,
    /// The plan, as a step list.
    plan: []const []const u8,
};

pub const Agent = struct {
    /// The pane's name: what the person calls it.
    name: []const u8,
    repo: []const u8,
    branch: []const u8,
    /// The agent's kind, as its own program names it: `omp`, `claude code`,
    /// `codex`, `pi`.
    kind: []const u8,
    machine: usize,
    status: Status,
    /// The trailing slot: the time alone, never the words the glyph says.
    since: []const u8,
    /// Waiting on this, when the status is `.needs_you`.
    question: ?Question = null,
    /// Finished work nobody has marked yet.
    reviewed: bool = false,
    /// What the session's own view shows, oldest first.
    transcript: []const Turn = &.{},
};

pub const max_machines = 4;
pub const max_agents = 16;

pub const machines = [max_machines]Machine{
    .{ .name = "mac-studio", .icon = "desktopcomputer", .link = .online, .version = "0.9.5", .agents = 5 },
    .{ .name = "macbook-air", .icon = "desktopcomputer", .link = .online, .version = "0.9.5", .agents = 4 },
    .{ .name = "vps-fra", .icon = "cube", .link = .blocked, .version = "0.9.4", .agents = 2 },
    .{ .name = "old-imac", .icon = "desktopcomputer", .link = .offline, .version = "0.8.2", .agents = 0, .enabled = false },
};

/// The board's demonstration fleet, in the order the board reads it: what
/// needs the person first, then working, to review, idle — each newest first.
pub const demo_agents = [11]Agent{
    .{
        .name = "Fix the auth suite",
        .repo = "herdr-mobile",
        .branch = "fix/login",
        .kind = "omp",
        .machine = 0,
        .status = .needs_you,
        .since = "3m",
        .question = .{
            .text = "The suite is red on main, and the fix is a timeout. Re-run it?",
            .command = "bun test --filter auth --bail",
            .options = &.{
                .{ .key = "1", .label = "1. Yes, run it" },
                .{ .key = "2", .label = "2. Yes, don't ask again", .standing = true },
                .{ .key = "3", .label = "3. No", .negative = true },
            },
        },
        .transcript = &.{
            .{ .you = "The auth suite is red on main. Take a look before the release." },
            .{ .worked = .{
                .title = "Ran 3 commands",
                .detail = "bun test --filter auth",
                .tail = &.{ "1 failing: refresh keeps the old token", "0 passing (2.4s)" },
            } },
            .{ .said = "Found it. `auth/refresh.test.ts` sleeps 50 ms and the CI box is slower than that on a cold start. The token is fine; the test is not." },
            .{ .worked = .{
                .title = "Edited 1 file",
                .detail = "app/test/auth/refresh.test.ts",
                .tail = &.{"+ await waitFor(() => session.token !== old, 2_000)"},
            } },
            .{ .said = "Fixed the wait, and the suite should be green now. It needs one more full run against the container image." },
        },
    },
    .{
        .name = "Add JMAP pagination",
        .repo = "nanomail",
        .branch = "feat/paging",
        .kind = "claude code",
        .machine = 1,
        .status = .needs_you,
        .since = "9m",
        .question = .{
            .text = "Write this file? It is outside the checkout.",
            .command = "~/Library/Application Support/nanomail/state.db",
            .options = &.{
                .{ .key = "1", .label = "1. Allow once" },
                .{ .key = "2", .label = "2. No, use the temp dir", .negative = true },
            },
        },
    },
    .{
        .name = "Rewrite the board in Zig",
        .repo = "nanoui",
        .branch = "herdr-mobile",
        .kind = "omp",
        .machine = 0,
        .status = .working,
        .since = "12m",
        .transcript = &.{
            .{ .you = "Start the native port. The board first, the ink palette." },
            .{ .worked = .{ .title = "Read 6 files", .detail = "docs/DESIGN.md" } },
            .{ .said = "The palette is ported. The board's sections, the one card and the rows are next." },
        },
    },
    .{
        .name = "Port the terminal renderer",
        .repo = "nanoui",
        .branch = "feat/terminal",
        .kind = "codex",
        .machine = 1,
        .status = .working,
        .since = "26m",
    },
    .{
        .name = "Sort the inbox triage",
        .repo = "nanomail",
        .branch = "main",
        .kind = "pi",
        .machine = 2,
        .status = .working,
        .since = "41m",
    },
    .{
        .name = "Fix the iOS keyboard inset",
        .repo = "nanoui",
        .branch = "fix/inset",
        .kind = "omp",
        .machine = 0,
        .status = .to_review,
        .since = "1h",
    },
    .{
        .name = "Docs: the host protocol",
        .repo = "herdr-mobile",
        .branch = "docs/host",
        .kind = "claude code",
        .machine = 1,
        .status = .to_review,
        .since = "2h",
    },
    .{
        .name = "Land the flake fix",
        .repo = "herdr-mobile",
        .branch = "fix/flake",
        .kind = "codex",
        .machine = 2,
        .status = .to_review,
        .since = "3h",
    },
    .{
        .name = "Prune the vendored fonts",
        .repo = "nanoui",
        .branch = "chore/fonts",
        .kind = "pi",
        .machine = 0,
        .status = .idle,
        .since = "5h",
    },
    .{
        .name = "Cache the glyph atlas",
        .repo = "nanoui",
        .branch = "perf/atlas",
        .kind = "omp",
        .machine = 0,
        .status = .idle,
        .since = "yesterday",
    },
    .{
        .name = "Write the release notes",
        .repo = "herdr-mobile",
        .branch = "main",
        .kind = "claude code",
        .machine = 1,
        .status = .idle,
        .since = "2d",
    },
};

test "the demo fleet has one machine index per agent" {
    for (demo_agents) |a| try std.testing.expect(a.machine < max_machines);
}

test "a waiting agent names what it waits on" {
    for (demo_agents) |a| {
        if (a.status == .needs_you) try std.testing.expect(a.question != null);
    }
}

test "every question offers an assent and a decline" {
    for (demo_agents) |a| {
        const q = a.question orelse continue;
        var yes = false;
        var no = false;
        for (q.options) |o| {
            if (o.negative) no = true else yes = true;
        }
        try std.testing.expect(yes and no);
    }
}
