//! Charts: a frame with a grid and a series drawn in it — a line, an area, a
//! bar per value, or a dot. The marks go through `ui.canvas`, so a chart costs
//! one leaf and the triangles its marks are made of; the numbers at the two
//! ends are the only texts.
//!
//!     _ = kit.plot(c, &.{
//!         .{ .values = &.{ 0.2, 0.7, 0.4, 0.9 }, .kind = .line },
//!         .{ .values = &.{ 0.5, 0.5, 0.8, 0.3 }, .kind = .bars, .color = theme.muted },
//!     }, .{ .height = 140 });
const std = @import("std");
const ui = @import("../ui/ui.zig");
const kit = @import("kit.zig");
const Color = ui.Color;

/// How a series is drawn.
pub const Kind = enum { line, area, bars, dot };

pub const Series = struct {
    values: []const f32,
    kind: Kind = .line,
    /// Its own colour, over the accent.
    color: ?Color = null,
};

pub const Options = struct {
    height: f32 = 120,
    width: ui.Length = .fill,
    /// The range drawn, or null to fit the data.
    min: ?f32 = null,
    max: ?f32 = null,
    /// The lines across it, under the marks.
    grid: usize = 4,
    /// The two numbers at its ends.
    labels: bool = true,
};

/// Where a value sits in the band `lo`..`hi`, 0 at the top.
fn at(v: f32, lo: f32, hi: f32, h: f32) f32 {
    const span = hi - lo;
    if (span <= 0) return h;
    return h - std.math.clamp((v - lo) / span, 0, 1) * h;
}

/// The chart: a grid, then each series in it, a number at either end.
pub fn plot(c: *ui.Context, series: []const Series, opts: Options) void {
    const t = kit.tokens(c);
    // The range: what the app said, or what the data is.
    var lo: f32 = std.math.inf(f32);
    var hi: f32 = -std.math.inf(f32);
    for (series) |s| for (s.values) |v| {
        lo = @min(lo, v);
        hi = @max(hi, v);
    };
    if (lo > hi) {
        lo = 0;
        hi = 1;
    }
    // A bar is measured from zero: its floor is the axis, not the smallest
    // value, so no bar comes out with nothing to draw.
    for (series) |s| if (s.kind == .bars) {
        lo = @min(lo, 0);
    };
    lo = opts.min orelse lo;
    hi = opts.max orelse hi;
    if (hi - lo < 1e-6) hi = lo + 1;

    const row = ui.div(c).row().h(opts.height).itemsStretch().gap(4);
    c.node(row.index).style.width = opts.width;
    defer row.end();

    if (opts.labels) {
        const gutter = ui.div(c).column().w(38).hFull().justifyBetween().itemsEnd();
        defer gutter.end();
        ui.text(c, c.print("{d:.2}", .{hi}), .{ .size = 10, .color = t.muted, .mono = true });
        ui.text(c, c.print("{d:.2}", .{lo}), .{ .size = 10, .color = t.muted, .mono = true });
    }

    const cv = ui.canvas(c, .{ .width = .fill, .height = .fill });
    const w = cv.size.w;
    const h = cv.size.h;
    // Its box is known from the frame before: until then it is built again.
    if (w <= 0 or h <= 0) {
        c.changed = true;
        return;
    }

    // The grid, and the floor under it a little stronger.
    for (0..opts.grid + 1) |i| {
        const y = h * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(opts.grid));
        const floor = i == opts.grid;
        cv.line(.{ .x = 0, .y = y }, .{ .x = w, .y = y }, .{ .width = 1, .color = t.border.alpha(if (floor) 0.9 else 0.35) });
    }

    for (series) |s| {
        const n = s.values.len;
        if (n == 0) continue;
        const col = s.color orelse t.primary;
        const step = if (n > 1) w / @as(f32, @floatFromInt(n - 1)) else 0;
        // The points, once, for whichever mark is drawn.
        const points = c.alloc().alloc(ui.Point, n) catch continue;
        for (s.values, 0..) |v, i| {
            points[i] = .{ .x = if (n > 1) step * @as(f32, @floatFromInt(i)) else w * 0.5, .y = at(v, lo, hi, h) };
        }
        switch (s.kind) {
            .line => cv.polyline(points, .{ .width = 1.5, .color = col }),
            .area => {
                // The band under the line, then the line itself over it.
                const band = c.alloc().alloc(ui.Point, n + 2) catch continue;
                @memcpy(band[0..n], points);
                band[n] = .{ .x = points[n - 1].x, .y = h };
                band[n + 1] = .{ .x = points[0].x, .y = h };
                cv.fill(band, col.alpha(0.16));
                cv.polyline(points, .{ .width = 1.5, .color = col });
            },
            .bars => {
                const slot = w / @as(f32, @floatFromInt(n));
                const bw = @max(2, slot * 0.62);
                for (points, 0..) |p, i| {
                    const x = slot * @as(f32, @floatFromInt(i)) + (slot - bw) * 0.5;
                    const top = @min(p.y, h);
                    cv.rect(.{ .x = x, .y = top, .w = bw, .h = h - top }, col, 2);
                }
            },
            .dot => for (points) |p| cv.circle(p, 2.2, col),
        }
    }
}
