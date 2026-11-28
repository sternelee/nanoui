//! A stack of pages: a header with the way back and the page's title, and the
//! page itself under it, sliding in when a deeper one is pushed.
//!
//!     var nav = kit.nav_stack.begin(c, .{ .title = page_title, .depth = depth });
//!     …the page…
//!     if (nav.back and nav.back) {}  // read before `end`
//!     nav.end();
//!
//! The stack itself is the app's: a depth of 1 is the root, where there is
//! nothing to go back to, and every deeper page is a page the app has pushed.
//! The edge swipe a phone has is not here yet — the chevron is the way back.
const std = @import("std");
const ui = @import("../ui/ui.zig");
const kit = @import("kit.zig");
const motion = ui.motion;

pub const Options = struct {
    title: []const u8 = "",
    /// How many pages deep this one is: 1 is the root.
    depth: usize = 1,
    height: ui.Length = .fill,
};

pub const Stack = struct {
    c: *ui.Context,
    outer: ui.Div,
    body: ui.Div,
    /// The back chevron was pressed this frame: the app pops its stack.
    back: bool = false,

    pub fn end(s: *Stack) void {
        s.body.end();
        s.outer.end();
    }
};

/// Opens the header and the page under it.
pub fn begin(c: *ui.Context, opts: Options) Stack {
    const t = kit.tokens(c);
    const outer = ui.div(c).column().wFull().hFull();
    c.node(outer.index).style.height = opts.height;
    var back = false;
    {
        const head = ui.div(c).row().wFull().itemsCenter().gap(6).px(12).py(8).bg(t.surface).border(t.border);
        defer head.end();
        // The way back is only there when there is a page behind this one.
        if (opts.depth > 1) {
            if (kit.iconButton(c, "chevron.left", .{ .size = .sm }).clicked) {
                back = true;
                c.changed = true;
            }
            ui.text(c, opts.title, .{ .size = 15, .weight = .semibold, .color = t.foreground });
        } else ui.text(c, opts.title, .{ .size = 17, .weight = .bold, .color = t.foreground });
    }
    // A deeper page slides in from the right; the root does not move.
    const f = if (opts.depth > 1)
        motion.present(c, c.print("nav-page-{d}", .{opts.depth}), true, .{
            .initial = .{ .x = 24, .opacity = 0 },
            .transition = .{ .spring = motion.Spring.snappy },
        }) orelse motion.Frame{}
    else
        motion.Frame{};
    const body = ui.div(c).column().grow().wFull().p(12).gap(8).motion(f);
    return .{ .c = c, .outer = outer, .body = body, .back = back };
}
