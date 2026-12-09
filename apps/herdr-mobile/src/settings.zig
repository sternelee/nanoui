//! Settings: the few switches that change how agents behave here, and what
//! this build is. Nothing needs an account, so there is no account section.
const std = @import("std");
const ui = @import("nanoui").ui;
const theme = @import("theme.zig");
const kit = @import("kit.zig");
const state = @import("state.zig");

const th = theme.ink;
const tx = theme.tx;
const Gap = theme.Gap;
const Radius = theme.Radius;
const Size = theme.IconSize;

pub fn view(s: *state.State, c: *ui.Context) void {
    const root = ui.div(c).column().wFull().hFull().bg(th.bg).safeArea();
    defer root.end();

    var bar = kit.pageBar(c, "Settings");
    bar.bar.end();
    if (bar.back) {
        s.screen = .board;
        c.changed = true;
    }

    const feed = ui.div(c).column().wFull().grow().scrollY().hideScrollBar();
    defer feed.end();

    agentsSection(s, c);
    appearanceSection(s, c);
    boardSection(s, c);
    aboutSection(s, c);
    footer(c);
}

fn agentsSection(s: *state.State, c: *ui.Context) void {
    sectionLabel(c, "Agents");
    if (kit.switchRow(c, "Hold to approve", &s.hold_to_confirm)) s.notify(c, "Hold to approve {s}", .{if (s.hold_to_confirm) "on" else "off"});
    divider(c);
    if (kit.switchRow(c, "Confirm risky answers", &s.confirm_risky)) s.notify(c, "Risky answers {s}", .{if (s.confirm_risky) "need a hold" else "answer on tap"});
    divider(c);
    if (kit.switchRow(c, "Haptics", &s.haptics)) s.notify(c, "Haptics {s}", .{if (s.haptics) "on" else "off"});
    divider(c);
    if (kit.switchRow(c, "Digest notifications", &s.digest)) s.notify(c, "Digest {s}", .{if (s.digest) "on" else "off"});
}

fn appearanceSection(s: *state.State, c: *ui.Context) void {
    sectionLabel(c, "Appearance");
    const box = ui.div(c).row().wFull().px(Gap.gutter).pb(Gap.sm).gap(Gap.sm).itemsCenter();
    defer box.end();
    const label = ui.div(c).grow().h(20);
    ui.text(c, "Theme", .{ .size = 15, .line_height = 20, .color = th.text });
    label.end();
    const labels = [_][]const u8{ "System", "Dark", "Light" };
    var idx: usize = @intFromEnum(s.appearance);
    const seg = ui.div(c).w(196);
    if (ui.segmented(c, &labels, &idx)) {
        s.appearance = @enumFromInt(idx);
        s.notify(c, "Theme: {s}", .{s.appearance.label()});
    }
    seg.end();
}

fn boardSection(s: *state.State, c: *ui.Context) void {
    sectionLabel(c, "Board");
    if (kit.switchRow(c, "Show when things finished", &s.show_times)) s.notify(c, "Times {s}", .{if (s.show_times) "shown" else "hidden"});
    divider(c);
    row(c, "Fold idle agents", c.print("{s}", .{"After a while they leave the list"}), .{});
}

fn aboutSection(s: *state.State, c: *ui.Context) void {
    sectionLabel(c, "About");
    row(c, "Version", "0.1.0 · nanoui", .{});
    divider(c);
    row(c, "Host protocol", "herdr 1.4 · ACP", .{});
    divider(c);
    const how = kit.pressRow(c, "how-it-works", 52);
    ui.icon(c, "info.circle", .{ .size = Size.row, .color = th.text_secondary });
    const g = ui.div(c).w(Gap.md);
    g.end();
    const title = ui.div(c).grow().h(20);
    ui.text(c, "How it works", .{ .size = 15, .line_height = 20, .color = th.text });
    title.end();
    kit.chevron(c);
    const hit = how.clicked();
    how.end();
    if (hit) {
        s.sheet = .about;
        c.changed = true;
    }
}

fn sectionLabel(c: *ui.Context, text: []const u8) void {
    const box = ui.div(c).wFull().px(Gap.gutter).pt(Gap.lg).pb(Gap.xs);
    defer box.end();
    ui.text(c, text, .{ .size = 12, .weight = .semibold, .line_height = 16, .color = th.text_tertiary });
}

fn divider(c: *ui.Context) void {
    const box = ui.div(c).wFull().px(Gap.gutter);
    defer box.end();
    const line = ui.div(c).h(1).wFull().bg(th.hairline);
    line.end();
}

fn row(c: *ui.Context, title: []const u8, value: []const u8, _: struct {}) void {
    const box = ui.div(c).row().itemsCenter().wFull().minH(52).px(Gap.gutter).gap(Gap.sm);
    defer box.end();
    const lead = ui.div(c).grow().h(20);
    ui.text(c, title, .{ .size = 15, .line_height = 20, .color = th.text });
    lead.end();
    ui.text(c, value, .{ .size = 13.5, .line_height = 18, .color = th.text_secondary, .truncate = .ellipsis });
}

fn footer(c: *ui.Context) void {
    const box = ui.div(c).column().wFull().px(Gap.gutter).pt(Gap.lg).pb(Gap.xl).gap(Gap.xs);
    defer box.end();
    ui.text(c, "This build is the interface: the fleet on the board is a demonstration. The transport, the host protocol and ACP sessions come next.", .{
        .size = 13.5,
        .line_height = 20,
        .wrap = true,
        .color = th.text_tertiary,
    });
}
