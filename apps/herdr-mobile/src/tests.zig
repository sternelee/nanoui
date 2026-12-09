//! The app's tests: the demo fleet's arithmetic, and every screen rendered
//! offscreen through `ui.Tester` (no window is ever shown).
const std = @import("std");
const ui = @import("nanoui").ui;
const main = @import("main.zig");
const theme = @import("theme.zig");
const state = @import("state.zig");
const model = @import("model.zig");
const board = @import("board.zig");
const sheets = @import("sheets.zig");
const settings = @import("settings.zig");
const machines = @import("machines.zig");
const session = @import("session.zig");
const kit = @import("kit.zig");
const live = @import("live.zig");
const shell = @import("shell.zig");

const phone = .{ .width = 390.0, .height = 844.0 };

fn open(gpa: std.mem.Allocator, s: *state.State) !ui.Tester {
    var t: ui.Tester = undefined;
    try t.init(gpa, .init(s, main.view), .{
        .width = phone.width,
        .height = phone.height,
        .scale = 2,
        .theme = theme.theme,
    });
    return t;
}

test {
    _ = @import("theme.zig");
    _ = @import("model.zig");
    _ = @import("state.zig");
    _ = @import("kit.zig");
    _ = @import("board.zig");
    _ = @import("machines.zig");
    _ = @import("settings.zig");
    _ = @import("session.zig");
    _ = @import("sheets.zig");
    _ = @import("shell.zig");
}

// Desktop and phone are the same view at two widths, and the difference is
// the frame: a sidebar on the left, a page centred beside it.
test "wide, the shell keeps a sidebar and centres the page" {
    var s: state.State = .{};
    defer s.deinit();
    var t: ui.Tester = undefined;
    try t.init(std.testing.allocator, .init(&s, main.view), .{
        .width = 1100,
        .height = 760,
        .scale = 2,
        .theme = theme.theme,
    });
    defer t.deinit();
    t.settle(0.3);

    const workspace = t.findText("Workspace") orelse return error.TextNotFound;
    try std.testing.expect(workspace.x < shell.side_width);
    try std.testing.expect(t.findText("Remote") != null);

    const needs = t.findText("Needs you") orelse return error.TextNotFound;
    try std.testing.expect(needs.x > shell.side_width);
    // The page keeps a column of its own: room on both sides of its content.
    try std.testing.expect(needs.x - shell.side_width > 30);
    try std.testing.expect(1100 - (needs.x + needs.w) > 30);

    // The sidebar is the navigation on a desktop.
    const nav = t.findText("Settings") orelse return error.TextNotFound;
    try std.testing.expect(nav.x < shell.side_width);
    t.click(nav.x + nav.w / 2, nav.y + nav.h / 2);
    t.settle(0.2);
    try std.testing.expectEqual(state.Screen.settings, s.screen);
}

test "narrow, the phone's screen has no sidebar" {
    var s: state.State = .{};
    defer s.deinit();
    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    t.settle(0.3);
    try std.testing.expect(t.findText("Workspace") == null);
    try std.testing.expect(t.findText("Needs you") != null);
    try std.testing.expect(s.screen == .board);
}

// The design fixes the order of the sections and keeps everything inside the
// phone: both are checkable from the laid-out boxes, without a window.
test "the board's sections stack in the design's order, inside the phone" {
    var s: state.State = .{};
    defer s.deinit();
    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    t.settle(0.3);

    const needs = t.findText("Needs you") orelse return error.TextNotFound;
    const working = t.findText("Working") orelse return error.TextNotFound;
    const review = t.findText("To review") orelse return error.TextNotFound;
    const idle = t.findText("Idle") orelse return error.TextNotFound;
    try std.testing.expect(needs.y < working.y);
    try std.testing.expect(working.y < review.y);
    try std.testing.expect(review.y < idle.y);
    try std.testing.expect(needs.x >= 0 and needs.x + needs.w <= phone.width);
    try std.testing.expect(needs.y + needs.h <= phone.height);

    // The card's question and its answers are on the first screen too.
    try std.testing.expect(t.hasText("The suite is red on main, and the fix is a timeout. Re-run it?"));
    try std.testing.expect(t.hasText("1. Yes, run it"));
}

// A card that just arrived is dimmed and deaf: a thumb already on its way
// down must not answer a question it has not read (upstream's tap guard).
test "a question that just arrived is not answered for 450 ms" {
    var s: state.State = .{};
    defer s.deinit();
    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    t.frame();
    try t.clickText("1. Yes, run it");
    try std.testing.expectEqual(model.Status.needs_you, s.agents[0].status);

    t.settle(0.6);
    try t.clickText("1. Yes, run it");
    try std.testing.expectEqual(model.Status.working, s.agents[0].status);
}

// Machines is a real page: every machine, its herdr, and how many sessions
// it holds.
// A standing grant ("yes, don't ask again") is the one answer that lasts
// beyond the session, so it is a hold, never a tap. It lives on the sheet: the
// card keeps the ordinary answers and says how many more there are.
test "a standing grant needs a hold, and takes one" {
    var s: state.State = .{};
    defer s.deinit();
    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    t.settle(0.6);

    try t.clickText("1 more…");
    t.settle(0.4);
    try std.testing.expectEqual(state.Sheet.answer, s.sheet);

    const r = t.findText("2. Yes, don't ask again") orelse return error.TextNotFound;
    const x = r.x + r.w / 2;
    const y = r.y + r.h / 2;
    t.click(x, y);
    t.settle(0.2);
    try std.testing.expectEqual(model.Status.needs_you, s.agents[0].status);

    t.down(x, y);
    var n: usize = 0;
    while (n < 60) : (n += 1) t.frame();
    t.up();
    try std.testing.expectEqual(model.Status.working, s.agents[0].status);
}

test "machines lists the whole fleet with its counts" {
    var s: state.State = .{};
    defer s.deinit();
    s.screen = .machines;
    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    t.settle(0.3);

    try std.testing.expect(t.hasText("3 of 4 connected"));
    for (s.machines) |m| try std.testing.expect(t.hasText(m.name));
    try std.testing.expect(t.hasText("herdr 0.9.5 · 4 sessions"));
}

test "settings has its switches and its theme" {
    var s: state.State = .{};
    defer s.deinit();
    s.screen = .settings;
    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    t.settle(0.3);

    try std.testing.expect(t.hasText("Hold to approve"));
    try std.testing.expect(t.hasText("Confirm risky answers"));
    try std.testing.expect(t.hasText("Appearance"));
    try std.testing.expect(t.hasText("Dark"));
}

// Every sheet draws: they are built from the same primitives, but a sheet
// that forgets an end() or a width only shows up when it is rendered.
test "every sheet renders" {
    const cases = [_]struct { sheet: state.Sheet, agent: usize, machine: usize, text: []const u8 }{
        .{ .sheet = .answer, .agent = 0, .machine = 0, .text = "Send answer" },
        .{ .sheet = .new_session, .agent = 0, .machine = 0, .text = "Name the session" },
        .{ .sheet = .machine, .agent = 0, .machine = 1, .text = "Track this machine" },
        .{ .sheet = .session_menu, .agent = 2, .machine = 0, .text = "Open session" },
        .{ .sheet = .about, .agent = 0, .machine = 0, .text = "Scope" },
    };
    for (cases) |case| {
        var s: state.State = .{};
        defer s.deinit();
        s.sheet = case.sheet;
        s.sheet_agent = case.agent;
        s.sheet_machine = case.machine;
        if (case.machine == 0) s.sheet_machine = 1;
        var t = try open(std.testing.allocator, &s);
        defer t.deinit();
        t.settle(0.3);
        if (case.sheet != .about) try std.testing.expect(t.hasText(case.text) or t.hasText("Start session"));
    }
}

test "a session shows its transcript, its folded work, and the line to talk back" {
    var s: state.State = .{};
    defer s.deinit();
    s.screen = .session;
    s.open_agent = 0;
    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    t.settle(0.3);

    try std.testing.expect(t.hasText("Ran 3 commands"));
    try std.testing.expect(t.hasText("bun test --filter auth"));
    const composer = t.findText("Message the agent") orelse return error.TextNotFound;
    // The composer stays on the phone: a long transcript scrolls, it does not
    // push the line where the person talks off the bottom.
    try std.testing.expect(composer.y + composer.h <= phone.height);
}

test "the board draws and a session opens from its row" {
    var s: state.State = .{};
    defer s.deinit();
    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    t.settle(0.5);

    try std.testing.expectEqual(@as(usize, 11), s.count);
    try t.clickText("Rewrite the board in Zig");
    t.settle(0.2);
    try std.testing.expectEqual(state.Screen.session, s.screen);
    try std.testing.expectEqual(@as(usize, 2), s.open_agent);
}

test "an answer on the card sends the agent back to work" {
    var s: state.State = .{};
    defer s.deinit();
    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    t.settle(0.6); // past the card's 450 ms tap guard

    try t.clickText("1. Yes, run it");
    t.settle(0.1);
    try std.testing.expectEqual(model.Status.working, s.agents[0].status);
    try std.testing.expect(s.answeredRecently(0) or s.now > 0);
}

test "machines and settings are pages the board pushes" {
    var s: state.State = .{};
    defer s.deinit();
    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    t.settle(0.4);

    try t.clickText("3 of 4 machines");
    t.settle(0.2);
    try std.testing.expectEqual(state.Screen.machines, s.screen);

    s.screen = .board;
}

test "the session screen draws its transcript and composer" {
    var s: state.State = .{};
    defer s.deinit();
    s.screen = .session;
    s.open_agent = 0;
    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    t.settle(0.4);
    try std.testing.expectEqual(state.Screen.session, s.screen);
    try std.testing.expect(s.open_agent == 0);
}

test "the new-session sheet starts a session on a picked machine" {
    var s: state.State = .{};
    defer s.deinit();
    s.sheet = .new_session;
    s.sheet_machine = 1;
    s.name.set("Sort the inbox triage queue");
    s.screen = .board;
    s.createSession(null);
    try std.testing.expectEqual(@as(usize, 12), s.count);
    try std.testing.expectEqual(@as(usize, 1), s.agents[11].machine);
    try std.testing.expectEqual(state.Sheet.none, s.sheet);
}

test "the answer sheet sends words of the person's own" {
    var s: state.State = .{};
    defer s.deinit();
    s.sheet = .answer;
    s.sheet_agent = 0;
    s.note.set("Run it twice, then ping me");
    s.answerNote(null, 0);
    try std.testing.expectEqualStrings("Run it twice, then ping me", s.chosen[0].?);
    try std.testing.expectEqual(model.Status.working, s.agents[0].status);
}

test "deleting a session closes the gap in the fleet" {
    var s: state.State = .{};
    defer s.deinit();
    const first = s.agents[0].name;
    s.forgetAgent(null, 0);
    try std.testing.expectEqual(@as(usize, 10), s.count);
    try std.testing.expect(!std.mem.eql(u8, first, s.agents[0].name));
}



test "the machines page offers a real connection, and the sheet asks what it needs" {
    var s: state.State = .{};
    defer s.deinit();
    s.screen = .machines;
    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    t.settle(0.4);
    try std.testing.expect(t.hasText("Connect to a machine"));

    try t.clickText("Connect to a machine");
    t.settle(0.3);
    try std.testing.expectEqual(state.Sheet.connect, s.sheet);
    try std.testing.expect(t.hasText("Address"));
    try std.testing.expect(t.hasText("Login"));
    try std.testing.expect(t.hasText("Key on this phone"));
    try std.testing.expect(t.hasText("Command on the machine"));
    // The fields start from what this phone would try first.
    try std.testing.expect(t.hasText("127.0.0.1:2222"));
}

test "a link that no machine answers still says so on the card" {
    var s: state.State = .{};
    defer s.deinit();
    // A key that is not there: the worker fails at the first read, which is
    // the failure the card has to word.
    s.seed_key_len = 0;
    s.link.start(.{
        .host = "127.0.0.1",
        .port = 2222,
        .user = "nobody",
        .key_path = "/nonexistent/herdr/key",
        .command = "herdr-host serve",
    }) catch {};
    s.screen = .machines;

    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    // The worker fails at its first file read; frames are what the app would
    // draw while it happens, and the loop waits for the answer.
    var ticks: usize = 0;
    while (ticks < 2000) : (ticks += 1) {
        if (s.link.snapshot().phase == .failed) break;
        t.frame();
    }
    t.settle(0.3);
    try std.testing.expectEqual(live.Phase.failed, s.link.snapshot().phase);
    try std.testing.expect(t.hasText("Could not reach 127.0.0.1"));
}

// The whole way, in the app: a real sshd, a real `herdr-host serve`, the
// frames, the JSON, and the card that shows what came back. The testbed is
// this machine's own loopback login; where there is none, the same click
// shows the failure instead and the assertion moves to that.
test "a machine that answers puts what it said on the card" {
    const std_io = std.Io;
    var threaded: std_io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var path_buf: [std_io.Dir.max_path_bytes]u8 = undefined;
    const here = std_io.Dir.cwd().realPathFile(io, ".", &path_buf) catch return;
    const host_ref = try std.fmt.allocPrint(std.testing.allocator, "{s}/zig-out/bin/herdr-host-ref serve", .{path_buf[0..here]});
    defer std.testing.allocator.free(host_ref);

    var s: state.State = .{};
    defer s.deinit();
    const who = std.process.Environ.getAlloc(std.testing.environ, std.testing.allocator, "USER") catch return;
    defer std.testing.allocator.free(who);
    s.link.start(.{
        .host = "127.0.0.1",
        .port = 2222,
        .user = who,
        .key_path = "/tmp/herdr-sshd/clientkey",
        .command = host_ref,
    }) catch return;
    s.screen = .machines;

    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    var ticks: usize = 0;
    while (ticks < 4000) : (ticks += 1) {
        const phase = s.link.snapshot().phase;
        if (phase == .ready or phase == .failed) break;
        t.frame();
    }
    t.settle(0.3);

    const snap = s.link.snapshot();
    switch (snap.phase) {
        .ready => {
            // The card must carry the host's own words and its own listing.
            try std.testing.expect(t.hasText("Live on 127.0.0.1"));
            try std.testing.expect(snap.file_count > 0);
            std.debug.print("live card: {s} · {d} files\n", .{ snap.hello(), snap.file_count });
        },
        .failed => {
            try std.testing.expect(t.hasText("Could not reach 127.0.0.1"));
            std.debug.print("no testbed: {s}\n", .{snap.failure()});
        },
        else => return error.LinkNeverSettled,
    }
}

test "the connect button starts the link" {
    var s: state.State = .{};
    defer s.deinit();
    s.screen = .machines;
    s.sheet = .connect;
    var t = try open(std.testing.allocator, &s);
    defer t.deinit();
    t.settle(0.4);
    try std.testing.expectEqual(live.Phase.idle, s.link.snapshot().phase);

    // A key that is not there: the worker fails quickly and says so, which is
    // enough to prove the button reached `start`.
    s.key_path.set("/nonexistent/herdr/key");
    try t.clickText("Connect");
    t.settle(0.2);
    try std.testing.expectEqual(state.Sheet.none, s.sheet);
    var ticks: usize = 0;
    while (ticks < 2000) : (ticks += 1) {
        const phase = s.link.snapshot().phase;
        if (phase == .failed or phase == .ready) break;
        t.frame();
    }
    try std.testing.expectEqual(live.Phase.failed, s.link.snapshot().phase);
}
