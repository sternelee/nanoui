//! A dock: panels as tabs of a group, with the engine under `ui.dock_view`
//! doing the layout, the tab strip, the dividers and the drags. This wrapper
//! keeps the two things a dock needs kept — the panel catalog the tree points
//! at, and the tree itself — so an app holds one value and draws it once a
//! frame.
//!
//!     var dock = kit.dock.Area{};
//!     dock.view(c, &.{ .{ .title = "Editor" }, .{ .title = "Outline" } }, .{}, s, Hooks);
//!
//! `Hooks` is what the panels draw: a `content(ctx, c, panel, rect)` that is
//! called inside the panel's own box, which is where the app writes into it.
//! `tab` and `header` are optional, as `ui.dock_view` says.
const std = @import("std");
const ui = @import("../ui/ui.zig");
const dock = ui.dock;
const view_mod = @import("../ui/dock_view.zig");
const kit = @import("kit.zig");

/// One panel: its title in the tab strip.
pub const Panel = struct {
    title: []const u8 = "",
};

/// A panel's id: its place in the list the dock was given.
pub const PanelId = dock.PanelId;
/// What a rect is, for a hook's signature.
pub const Rect = ui.Rect;

/// The most panels one dock takes.
pub const max_panels = 32;

pub const Options = struct {
    /// The dock's own look; left out, it is the kit's: surface panels, the
    /// border's gutters, the accent on a drop.
    style: ?view_mod.Style = null,
};

pub const Area = struct {
    tree: dock.Tree = undefined,
    state: view_mod.State = .{},
    /// The catalog the tree points at: filled from the panels it is given.
    catalog: [max_panels]dock.PanelInfo = @splat(.{}),
    /// How many panels the tree was built with, and of what.
    built: usize = 0,
    titles: [max_panels][]const u8 = @splat(""),

    /// Draws the dock: its tab strip, and the panel it shows.
    pub fn view(a: *Area, c: *ui.Context, panels: []const Panel, opts: Options, ctx: anytype, comptime Hook: type) void {
        a.build(panels);
        const t = kit.tokens(c);
        const style = opts.style orelse view_mod.Style{
            .background = t.background,
            .panel = t.surface,
            .header = t.surface,
            .border = t.border,
            .radius = t.radius,
            .divider_hot = t.primary.alpha(0.35),
            .drop = t.primary.alpha(0.22),
            .drop_border = t.primary,
        };
        view_mod.view(c, &a.tree, &a.state, style, ctx, Hook);
    }

    /// The panel the dock shows, or null while it holds none.
    pub fn shown(a: *const Area) ?dock.PanelId {
        return a.tree.nodes[a.tree.root].activePanel();
    }

    /// Fills the catalog and the tree the first time, and again when the
    /// panels are not the ones it was built with.
    fn build(a: *Area, panels: []const Panel) void {
        if (a.built == panels.len + 1) {
            var same = true;
            for (panels, 0..) |p, i| if (!std.mem.eql(u8, a.titles[i], p.title)) {
                same = false;
            };
            if (same) return;
        }
        const n = @min(panels.len, max_panels);
        for (panels[0..n], 0..) |p, i| {
            a.catalog[i] = .{ .title = p.title };
            a.titles[i] = p.title;
        }
        a.tree = dock.Tree.init(a.catalog[0..n]);
        for (0..n) |i| _ = a.tree.insert(@intCast(i), null);
        // Every insert makes its panel the active tab: the first is what a
        // dock opens on, as the list reads.
        if (n > 0) a.tree.setActive(a.tree.root, 0);
        a.built = n + 1;
    }
};

/// The tabs and the panel content, as `ui.dock_view` asks for them: the tab's
/// label is the panel's title (dimmed while it is not the one shown), and what
/// a panel holds is the app's `content(ctx, c, panel)`.
///
/// The app's state is expected to hold the dock as `dock` — the field the
/// compiler writes when a `<DockArea>` is used — so a tab can find its title.
pub fn Hooks(comptime App: type, comptime content_fn: fn (*App, *ui.Context, PanelId) void) type {
    return struct {
        pub fn tab(ctx: *App, c: *ui.Context, panel: PanelId, st: @import("../ui/dock_view.zig").TabState) void {
            const on = st.active;
            ui.text(c, ctx.dock.titles[@min(panel, max_panels - 1)], .{
                .size = 12,
                .weight = if (on) .medium else .regular,
                .color = if (on) c.theme.text else c.theme.muted,
            });
        }
        pub fn content(ctx: *App, c: *ui.Context, panel: PanelId, _: Rect) void {
            content_fn(ctx, c, panel);
        }
    };
}
