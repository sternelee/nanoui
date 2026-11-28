//! The changes between two texts: a line-by-line diff, drawn as a unified
//! view — the context in place, a removed line tinted red, an added one
//! green, each with the line number it has on either side.
//!
//!     const rows = try kit.diff.lines(c.alloc(), old_text, new_text);
//!     kit.diff.view(c, rows, .{ .height = .{ .px = 240 } });
//!
//! The diff is a longest-common-subsequence over lines: a line either matches
//! one in the other text (context), is only in the old (removed), or only in
//! the new (added). Above `max_lines` it gives up and shows the two texts as
//! one replaced block, so a frame cannot spend a second on a huge file.
const std = @import("std");
const ui = @import("../ui/ui.zig");
const kit = @import("kit.zig");

pub const Kind = enum { context, added, removed };

pub const Line = struct {
    kind: Kind,
    text: []const u8,
    /// Its 1-based place in the old text, or null for an added line.
    old_no: ?usize = null,
    /// Its 1-based place in the new text, or null for a removed one.
    new_no: ?usize = null,
};

/// The most lines either text may have before the diff stops comparing them.
pub const max_lines = 2000;

pub const Options = struct {
    height: ui.Length = .fill,
    line_height: f32 = 18,
    /// The two numbers before each line.
    numbers: bool = true,
};

/// The lines of a text: its `\n`-separated pieces, a final empty one dropped.
fn split(a: std.mem.Allocator, text: []const u8) ![][]const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |line| try out.append(a, std.mem.trimEnd(u8, line, "\r"));
    if (out.items.len > 0 and out.items[out.items.len - 1].len == 0) _ = out.pop();
    return out.items;
}

/// The diff, line by line: context, then what each side has on its own.
pub fn lines(a: std.mem.Allocator, old_text: []const u8, new_text: []const u8) ![]Line {
    const old = try split(a, old_text);
    const new = try split(a, new_text);
    var out: std.ArrayList(Line) = .empty;
    const n = old.len;
    const m = new.len;
    if (n > max_lines or m > max_lines) {
        // Too big to compare: the whole of one, then the whole of the other.
        for (old, 0..) |l, i| try out.append(a, .{ .kind = .removed, .text = l, .old_no = i + 1 });
        for (new, 0..) |l, i| try out.append(a, .{ .kind = .added, .text = l, .new_no = i + 1 });
        return out.items;
    }
    // The length of the longest common subsequence of the two suffixes, so a
    // walk from the start knows which way to step.
    const w = m + 1;
    const table = try a.alloc(usize, (n + 1) * w);
    @memset(table, 0);
    var i = n;
    while (i > 0) {
        i -= 1;
        var j = m;
        while (j > 0) {
            j -= 1;
            table[i * w + j] = if (std.mem.eql(u8, old[i], new[j]))
                table[(i + 1) * w + j + 1] + 1
            else
                @max(table[(i + 1) * w + j], table[i * w + j + 1]);
        }
    }
    i = 0;
    var j: usize = 0;
    while (i < n and j < m) {
        if (std.mem.eql(u8, old[i], new[j])) {
            try out.append(a, .{ .kind = .context, .text = old[i], .old_no = i + 1, .new_no = j + 1 });
            i += 1;
            j += 1;
        } else if (table[(i + 1) * w + j] >= table[i * w + j + 1]) {
            try out.append(a, .{ .kind = .removed, .text = old[i], .old_no = i + 1 });
            i += 1;
        } else {
            try out.append(a, .{ .kind = .added, .text = new[j], .new_no = j + 1 });
            j += 1;
        }
    }
    while (i < n) : (i += 1) try out.append(a, .{ .kind = .removed, .text = old[i], .old_no = i + 1 });
    while (j < m) : (j += 1) try out.append(a, .{ .kind = .added, .text = new[j], .new_no = j + 1 });
    return out.items;
}

/// How many lines were added and removed: what a header says.
pub const Counts = struct { added: usize = 0, removed: usize = 0 };
pub fn count(rows: []const Line) Counts {
    var n: Counts = .{};
    for (rows) |r| switch (r.kind) {
        .added => n.added += 1,
        .removed => n.removed += 1,
        .context => {},
    };
    return n;
}

/// The diff drawn: a column that scrolls, one row per line, tinted by what
/// became of it.
pub fn view(c: *ui.Context, rows: []const Line, opts: Options) void {
    const t = kit.tokens(c);
    const box = ui.div(c).column().wFull().scrollY().scrollbar(.{ .overlay = t.muted }).clip().bg(t.surface);
    c.node(box.index).style.height = opts.height;
    defer box.end();
    for (rows) |r| {
        const tint: ?ui.Color = switch (r.kind) {
            .added => t.success.alpha(0.16),
            .removed => t.danger.alpha(0.16),
            .context => null,
        };
        const row = ui.div(c).row().wFull().itemsCenter().gap(6).px(8).h(opts.line_height);
        if (tint) |bg| c.node(row.index).style.background = bg;
        defer row.end();
        if (opts.numbers) {
            var buf: [24]u8 = undefined;
            const old_s = if (r.old_no) |k| (std.fmt.bufPrint(&buf, "{d}", .{k}) catch "?") else " ";
            ui.text(c, c.print("{s:>4}", .{old_s}), .{ .size = 10, .mono = true, .color = t.muted });
            var buf2: [24]u8 = undefined;
            const new_s = if (r.new_no) |k| (std.fmt.bufPrint(&buf2, "{d}", .{k}) catch "?") else " ";
            ui.text(c, c.print("{s:>4}", .{new_s}), .{ .size = 10, .mono = true, .color = t.muted });
        }
        const col = switch (r.kind) {
            .added => t.success,
            .removed => t.danger,
            .context => t.foreground,
        };
        ui.text(c, r.text, .{ .size = 12, .mono = true, .color = col });
    }
}
