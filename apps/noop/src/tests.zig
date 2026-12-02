//! What noop decides without a screen: what GitHub said, what an agent's
//! answer says, and what a run turns into. `zig build test`.
const std = @import("std");
const types = @import("types.zig");
const gh = @import("gh.zig");
const prompt = @import("prompt.zig");
const store = @import("store.zig");
const nanoui = @import("nanoui");
const ui = nanoui.ui;
const app_state = @import("app_state.zig");
const settings_view = @import("settings_view.zig");
const view = @import("view.zig");
test {
    _ = @import("island.zig");
}

/// A state with no windows, for drawing a view offscreen. `notch` picks the
/// two geometries the island can take.
fn viewState(gpa: std.mem.Allocator, mem: *nanoui.kv.Memory, notch: bool) app_state.State {
    return .{
        .gpa = gpa,
        .io = std.testing.io,
        .app = undefined,
        .kv = mem.store(),
        .geom = if (notch)
            .{ .closed_w = 184, .row_h = 38, .open_h = 252, .x = 0, .y = 0, .panel_w = 460, .has_notch = true }
        else
            .{ .closed_w = 180, .row_h = 24, .open_h = 238, .x = 0, .y = 0, .panel_w = 460, .has_notch = false },
    };
}

const notifications =
    \\[
    \\  {"id":"1","unread":true,"reason":"review_requested",
    \\   "updated_at":"2026-01-02T03:04:05Z",
    \\   "subject":{"title":"Add the notch","url":"https://api.github.com/repos/a/b/pulls/7","type":"PullRequest"},
    \\   "repository":{"full_name":"a/b","html_url":"https://github.com/a/b"}},
    \\  {"id":"2","unread":true,"reason":"mention",
    \\   "updated_at":"2026-01-03T00:00:00Z",
    \\   "subject":{"title":"Crash on quit","url":"https://api.github.com/repos/a/b/issues/9","type":"Issue"},
    \\   "repository":{"full_name":"a/b","html_url":"https://github.com/a/b"}}
    \\]
;

test "notifications become items, newest first, with the page's own address" {
    const gpa = std.testing.allocator;
    const feed = try gpa.dupe(u8, notifications);
    defer gpa.free(feed);
    var reply = try gh.parse(gpa, .{ .out = feed, .code = 0, .err = "" });
    defer reply.free(gpa);
    try std.testing.expectEqual(gh.Reply.Status.ok, reply.status);
    try std.testing.expectEqual(@as(usize, 2), reply.items.len);
    // Newest first: the issue was updated later than the pull request.
    try std.testing.expectEqual(@as(u32, 9), reply.items[0].number);
    try std.testing.expectEqual(types.Kind.issue, reply.items[0].kind);
    try std.testing.expectEqual(types.Reason.mention, reply.items[0].reason);
    try std.testing.expectEqualStrings("a/b", reply.items[0].repo);
    try std.testing.expectEqualStrings("https://github.com/a/b/issues/9", reply.items[0].url);
    try std.testing.expectEqual(types.State.waiting, reply.items[0].state);
    try std.testing.expectEqual(types.Kind.pull, reply.items[1].kind);
    try std.testing.expectEqualStrings("https://github.com/a/b/pull/7", reply.items[1].url);
}

test "a signed-out gh is told apart from an empty one" {
    const gpa = std.testing.allocator;
    const said = try gpa.dupe(u8, "To get started with GitHub CLI, please run: gh auth login");
    defer gpa.free(said);
    const nothing = try gpa.dupe(u8, "");
    defer gpa.free(nothing);
    var out = try gh.parse(gpa, .{ .out = nothing, .code = 4, .err = said });
    defer out.free(gpa);
    try std.testing.expectEqual(gh.Reply.Status.needs_login, out.status);

    const brackets = try gpa.dupe(u8, "[]");
    defer gpa.free(brackets);
    var empty = try gh.parse(gpa, .{ .out = brackets, .code = 0, .err = "" });
    defer empty.free(gpa);
    try std.testing.expectEqual(gh.Reply.Status.ok, empty.status);
    try std.testing.expectEqual(@as(usize, 0), empty.items.len);
}

test "a thread whose words say 403 is still an inbox" {
    const gpa = std.testing.allocator;
    const out = try gpa.dupe(u8,
        \\[{"id":"7","reason":"subscribed","updated_at":"2026-02-01T00:00:00Z",
        \\  "subject":{"title":"rate limit 403 abuse","url":"https://api.github.com/repos/a/b/pulls/12","type":"PullRequest"},
        \\  "repository":{"full_name":"a/b","html_url":"https://github.com/a/b"}}]
    );
    defer gpa.free(out);
    const raw: gh.Raw = .{ .out = out, .code = 0, .err = "" };
    try std.testing.expectEqual(gh.Reply.Status.ok, gh.classify(raw));
    var reply = try gh.parse(gpa, raw);
    defer reply.free(gpa);
    try std.testing.expectEqual(@as(usize, 1), reply.items.len);
    try std.testing.expectEqualStrings("rate limit 403 abuse", reply.items[0].title);
}

test "a look asks about the bound repo's own inbox, not the whole account's" {
    const gpa = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const plain = try gh.repoArgs(arena.allocator(), "egoist/noop", false);
    try std.testing.expectEqual(@as(usize, 3), plain.len);
    try std.testing.expectEqualStrings("gh", plain[0]);
    try std.testing.expectEqualStrings("api", plain[1]);
    try std.testing.expectEqualStrings("repos/egoist/noop/notifications?per_page=50", plain[2]);
    const mine = try gh.repoArgs(arena.allocator(), "a/b", true);
    try std.testing.expectEqualStrings("repos/a/b/notifications?per_page=50&participating=true", mine[2]);
}

test "a title with quotes in it survives the trip through storage" {
    const gpa = std.testing.allocator;
    var mem: nanoui.kv.Memory = .{ .gpa = gpa };
    defer mem.deinit();
    const stores = mem.store();
    const items = [_]types.Item{.{
        .key = "1",
        .repo = "a/b",
        .number = 7,
        .kind = .pull,
        .reason = .mention,
        .title = "replies like \"1. Deny\" and a \\ backslash",
        .url = "https://github.com/a/b/pull/7",
        .updated = "2026-02-01T00:00:00Z",
        .body = "",
        .state = .waiting,
        .summary = "",
    }};
    try store.saveItems(gpa, stores, &items);
    // What was written is JSON a reader can parse, not just what noop can.
    const text = (try stores.get(gpa, "noop.items")).?;
    defer gpa.free(text);
    const parsed = try std.json.parseFromSlice(std.json.Value, gpa, text, .{});
    defer parsed.deinit();
    const back = store.loadItems(gpa, stores);
    defer {
        for (back) |*i| i.free(gpa);
        gpa.free(back);
    }
    try std.testing.expectEqual(@as(usize, 1), back.len);
    try std.testing.expectEqualStrings(items[0].title, back[0].title);
}

test "an answer is the last fenced json block with a status" {
    const gpa = std.testing.allocator;
    const said =
        \\I looked at the failing test.
        \\```json
        \\{"status":"needs_decision","summary":"Two ways to fix it.","question":"Which fix?",
        \\ "options":["A: revert the flag — 2 min","B: guard the call — 5 min"],"recommendation":"B"}
        \\```
    ;
    var r = prompt.parseResult(gpa, said) orelse return error.NoResult;
    defer r.free(gpa);
    try std.testing.expectEqual(types.Result.Status.needs_decision, r.status);
    try std.testing.expectEqualStrings("Which fix?", r.question);

    var d = try prompt.decisions(gpa, r);
    defer d.free(gpa);
    try std.testing.expectEqual(@as(usize, 2), d.options.items.len);
    // Recommended first, and lettered by the app, not the agent.
    try std.testing.expectEqualStrings("A", d.options.items[0].letter);
    try std.testing.expectEqualStrings("A", d.recommendation);
    try std.testing.expect(std.mem.indexOf(u8, d.options.items[0].text, "guard the call") != null);
}

test "more options than a notch can show are cut to two" {
    const gpa = std.testing.allocator;
    var r = types.Result{
        .status = .needs_decision,
        .question = &.{},
        .recommendation = &.{},
        .summary = &.{},
    };
    defer r.free(gpa);
    try r.options.append(gpa, try gpa.dupe(u8, "A: one"));
    try r.options.append(gpa, try gpa.dupe(u8, "B: two"));
    try r.options.append(gpa, try gpa.dupe(u8, "C: three"));
    var d = try prompt.decisions(gpa, r);
    defer d.free(gpa);
    try std.testing.expectEqual(@as(usize, 2), d.options.items.len);
}

test "a run's tail is one short line" {
    const gpa = std.testing.allocator;
    const text = "step one\nstep two\n\n  the last words\n";
    const tail = try prompt.tail(gpa, text);
    defer gpa.free(tail);
    try std.testing.expect(!std.mem.containsAtLeast(u8, tail, 1, "\n"));
    try std.testing.expect(std.mem.indexOf(u8, tail, "the last words") != null);
}

test "the prompt names the folder the agent must work in" {
    const gpa = std.testing.allocator;
    const item = types.Item{
        .key = "1",
        .repo = "a/b",
        .number = 7,
        .kind = .pull,
        .reason = .review_requested,
        .title = "Add the notch",
        .url = "https://github.com/a/b/pull/7",
        .updated = "2026-01-02T03:04:05Z",
        .body = "Please review.",
        .state = .waiting,
        .summary = &.{},
    };
    const text = try prompt.forItem(gpa, &item, "/Users/me/src/b");
    defer gpa.free(text);
    try std.testing.expect(std.mem.indexOf(u8, text, "/Users/me/src/b") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "a/b#7") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "\"status\"") != null);
}

test "the agent's argv puts the prompt on stdin, and its flags on the CLI" {
    const gpa = std.testing.allocator;
    const claude = try @import("agent.zig").args(gpa, .claude, "sonnet", "", false);
    defer free(gpa, claude);
    try std.testing.expect(std.mem.eql(u8, claude[claude.len - 1], "-"));
    try std.testing.expect(index(claude, "--output-format") != null);
    try std.testing.expect(index(claude, "--permission-mode") != null);

    const codex = try @import("agent.zig").args(gpa, .codex, "", "abc", true);
    defer free(gpa, codex);
    try std.testing.expect(std.mem.eql(u8, codex[0], "codex"));
    try std.testing.expect(index(codex, "resume") != null);
    try std.testing.expect(index(codex, "--sandbox") != null);
}

fn index(argv: []const []const u8, want: []const u8) ?usize {
    for (argv, 0..) |a, i| {
        if (std.mem.eql(u8, a, want)) return i;
    }
    return null;
}

fn free(gpa: std.mem.Allocator, argv: []const []const u8) void {
    for (argv) |a| gpa.free(a);
    gpa.free(argv);
}

test "a repo is read from what people paste, and anything else is refused" {
    var buf: [120]u8 = undefined;
    const cases = [_]struct { in: []const u8, want: ?[]const u8 }{
        .{ .in = "egoist/noop", .want = "egoist/noop" },
        .{ .in = "  egoist/noop\n", .want = "egoist/noop" },
        .{ .in = "https://github.com/egoist/noop", .want = "egoist/noop" },
        .{ .in = "https://github.com/egoist/noop/tree/main", .want = null },
        .{ .in = "github.com/egoist/noop.git", .want = "egoist/noop" },
        .{ .in = "https://github.com/egoist/noop?tab=readme", .want = "egoist/noop" },
        .{ .in = "https://github.com/egoist/noop/", .want = "egoist/noop" },
        .{ .in = "/Users/sternelee/www/github/search", .want = null },
        .{ .in = "egoist", .want = null },
        .{ .in = "egoist/", .want = null },
        .{ .in = "/noop", .want = null },
        .{ .in = "", .want = null },
    };
    for (cases) |case| {
        const got = types.repoFrom(&buf, case.in);
        if (case.want) |want| {
            try std.testing.expectEqualStrings(want, got orelse "?");
        } else {
            try std.testing.expect(got == null);
        }
    }
}

test "an inbox with nothing in it reads as an empty inbox" {
    const gpa = std.testing.allocator;
    const out = try gpa.dupe(u8, "[]");
    defer gpa.free(out);
    var reply = try gh.parse(gpa, .{ .out = out, .code = 0, .err = "" });
    defer reply.free(gpa);
    try std.testing.expectEqual(gh.Reply.Status.ok, reply.status);
    try std.testing.expectEqual(@as(usize, 0), reply.items.len);
}

test "chatter after the inbox does not break the read" {
    const gpa = std.testing.allocator;
    const out = try gpa.dupe(u8,
        \\[]
        \\A new release of gh is available: 2.0.0 → 2.1.0
        \\https://github.com/cli/cli/releases/tag/v2.1.0 [note] {}
    );
    defer gpa.free(out);
    var reply = try gh.parse(gpa, .{ .out = out, .code = 0, .err = "" });
    defer reply.free(gpa);
    try std.testing.expectEqual(gh.Reply.Status.ok, reply.status);
    try std.testing.expectEqual(@as(usize, 0), reply.items.len);
}

test "a warning before the inbox does not break the read" {
    const gpa = std.testing.allocator;
    const out = try gpa.dupe(u8, "gh: notice something\\n[]");
    defer gpa.free(out);
    var reply = try gh.parse(gpa, .{ .out = out, .code = 0, .err = "" });
    defer reply.free(gpa);
    try std.testing.expectEqual(gh.Reply.Status.ok, reply.status);
    try std.testing.expectEqual(@as(usize, 0), reply.items.len);
}

test "the every-row buttons move the interval" {
    const gpa = std.testing.allocator;
    var mem: nanoui.kv.Memory = .{ .gpa = gpa };
    defer mem.deinit();
    var state: app_state.State = .{
        .gpa = gpa,
        .io = std.testing.io,
        .app = undefined,
        .kv = mem.store(),
        .geom = .{
            .closed_w = 184,
            .row_h = 38,
            .open_h = 252,
            .x = 0,
            .y = 0,
            .panel_w = 460,
            .has_notch = true,
        },
    };
    defer state.deinit();
    var t: ui.Tester = undefined;
    try t.init(gpa, .init(&state, settings_view.view), .{});
    defer t.deinit();
    try t.clickText("+");
    try std.testing.expectEqual(@as(u32, 90), state.settings.every);
    try t.clickText("+");
    try std.testing.expectEqual(@as(u32, 120), state.settings.every);
    try t.clickText("−");
    try std.testing.expectEqual(@as(u32, 90), state.settings.every);
}

test "the expanded island draws on a notched screen" {
    const gpa = std.testing.allocator;
    var mem: nanoui.kv.Memory = .{ .gpa = gpa };
    defer mem.deinit();
    var state = viewState(gpa, &mem, true);
    defer state.deinit();
    state.open.state = .open;
    var t: ui.Tester = undefined;
    try t.init(gpa, .init(&state, view.view), .{ .width = 492, .height = 252 });
    defer t.deinit();
    // The spring needs a moment to grow the island before the rows draw.
    t.advance(1.0);
    // An empty inbox says so; the header and the gear are there.
    try std.testing.expect(t.containsText("Nothing waiting"));
}

fn holeRadii(t: *ui.Tester) std.ArrayList(f32) {
    var out: std.ArrayList(f32) = .empty;
    for (t.ctx.nodes.items) |n| switch (n.content) {
        .hole => |r| out.append(t.gpa, r) catch {},
        else => {},
    };
    return out;
}

test "the ears fold into the body as the island opens" {
    const gpa = std.testing.allocator;
    var mem: nanoui.kv.Memory = .{ .gpa = gpa };
    defer mem.deinit();

    // Closed capsule: two concave ears at the notch's corner radius.
    var closed = viewState(gpa, &mem, true);
    defer closed.deinit();
    var tc: ui.Tester = undefined;
    try tc.init(gpa, .init(&closed, view.capsule), .{ .width = 216, .height = 38 });
    defer tc.deinit();
    var ears = holeRadii(&tc);
    defer ears.deinit(gpa);
    try std.testing.expectEqual(@as(usize, 2), ears.items.len);
    for (ears.items) |r| try std.testing.expectApproxEqAbs(@as(f32, 16), r, 0.01);

    // Fully open: the ears are gone, one continuous rounded silhouette.
    var opened = viewState(gpa, &mem, true);
    defer opened.deinit();
    opened.open.state = .open;
    var to: ui.Tester = undefined;
    try to.init(gpa, .init(&opened, view.view), .{ .width = 492, .height = 252 });
    defer to.deinit();
    to.advance(2.0);
    var none = holeRadii(&to);
    defer none.deinit(gpa);
    try std.testing.expectEqual(@as(usize, 0), none.items.len);
}

test "the closed bar draws on a screen without a notch" {
    const gpa = std.testing.allocator;
    var mem: nanoui.kv.Memory = .{ .gpa = gpa };
    defer mem.deinit();
    var state = viewState(gpa, &mem, false);
    defer state.deinit();
    var t: ui.Tester = undefined;
    try t.init(gpa, .init(&state, view.capsule), .{});
    defer t.deinit();
    try std.testing.expect(t.findText("noop") != null);
}

// The window is as wide as what it paints: on a screen without a cutout
// there are no wings, so the bar is the whole window and a pointer at
// either edge still hovers it.
test "the bar's hover reaches both edges of its window" {
    const gpa = std.testing.allocator;
    var mem: nanoui.kv.Memory = .{ .gpa = gpa };
    defer mem.deinit();
    var state = viewState(gpa, &mem, false);
    defer state.deinit();
    const w = state.geom.capsuleW();
    try std.testing.expectEqual(@as(f32, 180), w);
    var t: ui.Tester = undefined;
    try t.init(gpa, .init(&state, view.capsule), .{ .width = w, .height = 24 });
    defer t.deinit();
    // Either edge, and the middle: all of it is the bar.
    t.moveTo(0.5, 12);
    try std.testing.expect(state.hover_capsule);
    t.moveTo(w - 0.5, 12);
    try std.testing.expect(state.hover_capsule);
    t.moveTo(w / 2, 23.5);
    try std.testing.expect(state.hover_capsule);
    // Below the window there is nothing to hover.
    t.moveTo(w / 2, 40);
    try std.testing.expect(!state.hover_capsule);
}

// On a notched screen the wings are the island's own black, spread each
// side of the capsule: a pointer on one hovers the island, and the
// concave hole cut out of it does not take the pointer away.
test "the notch capsule's wings hover with it" {
    const gpa = std.testing.allocator;
    var mem: nanoui.kv.Memory = .{ .gpa = gpa };
    defer mem.deinit();
    var state = viewState(gpa, &mem, true);
    defer state.deinit();
    const w = state.geom.capsuleW();
    var t: ui.Tester = undefined;
    try t.init(gpa, .init(&state, view.capsule), .{ .width = w, .height = 38 });
    defer t.deinit();
    // The capsule's middle.
    t.moveTo(w / 2, 19);
    try std.testing.expect(state.hover_capsule);
    // The left wing, outside the capsule's own 184: black, so it hovers.
    t.moveTo(6, 4);
    try std.testing.expect(state.hover_capsule);
    // The right wing.
    t.moveTo(w - 6, 4);
    try std.testing.expect(state.hover_capsule);
    // Past the wing: the screen, not the island.
    t.moveTo(w / 2, 60);
    try std.testing.expect(!state.hover_capsule);
}

// The island follows the pointer without nanoui marking a box hot, so the
// view must ask for every move to draw a frame: otherwise hovering it
// opens nothing, and leaving it folds nothing.
test "hovering the island opens it, and it asks for the pointer's moves" {
    const gpa = std.testing.allocator;
    var mem: nanoui.kv.Memory = .{ .gpa = gpa };
    defer mem.deinit();
    var state = viewState(gpa, &mem, false);
    defer state.deinit();
    const w = state.geom.capsuleW();
    var t: ui.Tester = undefined;
    try t.init(gpa, .init(&state, view.capsule), .{ .width = w, .height = 24 });
    defer t.deinit();
    // Nothing under the pointer: closed.
    t.moveTo(w / 2, 40);
    try std.testing.expect(!state.open.expanded());
    // Onto the bar: the intent opens, and the view wants the moves.
    t.moveTo(w / 2, 12);
    try std.testing.expect(state.hover_capsule);
    try std.testing.expect(state.open.expanded());
    try std.testing.expect(t.ctx.wants_moves);
}

// Leaving the island starts the grace period, then it folds: the panel
// window may leave the screen only once the springs rest closed.
test "leaving the island folds it after the grace period" {
    const gpa = std.testing.allocator;
    var mem: nanoui.kv.Memory = .{ .gpa = gpa };
    defer mem.deinit();
    var state = viewState(gpa, &mem, false);
    defer state.deinit();
    const w = state.geom.capsuleW();
    var t: ui.Tester = undefined;
    try t.init(gpa, .init(&state, view.capsule), .{ .width = w, .height = 24 });
    defer t.deinit();
    t.moveTo(w / 2, 12);
    try std.testing.expect(state.open.expanded());
    // The pointer leaves the window entirely (what `mouseExited` reports).
    t.moveTo(w / 2, 40);
    try std.testing.expect(!state.hover_capsule);
    // The grace period is 600ms; the intent is still open just before it.
    state.open.due = state.nowMs() + 1;
    _ = state.open.tick(state.nowMs());
    try std.testing.expect(state.open.expanded());
    _ = state.open.tick(state.nowMs() + 2);
    try std.testing.expectEqual(@import("island.zig").Open.State.closing, state.open.state);
    // The springs rest: closed, and the panel may go.
    state.open.settled();
    try std.testing.expect(state.open.mayHide());
}
