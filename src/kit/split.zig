//! A sidebar beside the content while there is room for both, and the content
//! alone when there is not — the shape an iPad's split view has: one column on
//! a phone, two on a desk. The band between them can be dragged to size the
//! sidebar, and what it is dragged to is what it keeps.
//!
//!     var s = kit.split.begin(c, .{ .width = 220 });
//!     if (s.wide) { …the sidebar… }
//!     kit.split.middle(&s);
//!     …the content…
//!     s.end();
const std = @import("std");
const ui = @import("../ui/ui.zig");
const kit = @import("kit.zig");

pub const Options = struct {
    /// How wide the sidebar is, until it is dragged.
    width: f32 = 240,
    min: f32 = 160,
    max: f32 = 460,
    /// Below this the sidebar is not drawn at all.
    breakpoint: f32 = 620,
    /// How tall the two columns are: the room the app gives them.
    height: ui.Length = .fill,
    draggable: bool = true,
};

pub const Split = struct {
    c: *ui.Context,
    row: ui.Div,
    /// The sidebar's column, open only while both show.
    side: ui.Div = undefined,
    /// The content's column, open from `middle` on.
    main: ui.Div = undefined,
    /// Whether both columns show: what the app asks before drawing a sidebar.
    wide: bool,
    opts: Options,
    main_open: bool = false,

    pub fn end(s: *Split) void {
        if (s.main_open) s.main.end();
        s.row.end();
    }
};

/// Opens the row, and the sidebar's column when both show.
pub fn begin(c: *ui.Context, opts: Options) Split {
    const wide = c.size.w >= opts.breakpoint;
    const row = ui.div(c).row().wFull().itemsStretch().gap(0);
    c.node(row.index).style.height = opts.height;
    var s: Split = .{ .c = c, .row = row, .wide = wide, .opts = opts };
    if (wide) {
        const w = c.state(f32, "split_width");
        if (w.* == 0) w.* = opts.width;
        w.* = std.math.clamp(w.*, opts.min, opts.max);
        s.side = ui.div(c).column().hFull().clip();
        c.node(s.side.index).style.width = .{ .px = w.* };
    }
    return s;
}

/// Closes the sidebar, draws the band that sizes it, and opens the content's
/// column. A narrow window has one column: this draws nothing and opens it.
pub fn middle(s: *Split) void {
    const c = s.c;
    const t = kit.tokens(c);
    if (s.wide) {
        s.side.end();
        if (s.opts.draggable) {
            // A band a few points wide, over the sidebar's edge: it is what a
            // pointer grabs to size the column beside it.
            const w = c.state(f32, "split_width");
            const band = ui.div(c).w(6).hFull().control();
            const it = band.interaction();
            const prev = c.state(f32, "split_prev_x");
            if (it.pressed) {
                if (prev.* != 0) w.* = std.math.clamp(w.* + (c.input.mouse.x - prev.*), s.opts.min, s.opts.max);
                prev.* = c.input.mouse.x;
                c.changed = true;
            } else prev.* = 0;
            if (it.hovered) c.node(band.index).style.background = t.primary.alpha(0.25);
            band.end();
        } else _ = ui.div(c).w(1).hFull().bg(t.border);
    }
    s.main = ui.div(c).column().grow().hFull().clip();
    s.main_open = true;
}
