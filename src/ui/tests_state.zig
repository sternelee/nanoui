//! `c.state`: a value an element keeps between frames, keyed by the node it
//! is asked of — a record's own defaults, and the zeroes of a flag, a number
//! or an enum, which `{}` cannot write.
const std = @import("std");
const testing = std.testing;
const ui = @import("ui.zig");

test "state keeps a flag, a number and a record, each starting empty" {
    const Probe = struct {
        frames: usize = 0,
        seen_empty: bool = false,
        seen_kept: bool = false,
        kept_word: bool = false,

        const Row = struct { open: bool = false, w: f32 = 12 };

        fn view(p: *@This(), c: *ui.Context) void {
            const flag = c.state(bool, "tree_open");
            const count = c.state(i32, "n");
            const row = c.state(Row, "row");
            switch (p.frames) {
                // A flag, a number and a record all start at nothing.
                0 => p.seen_empty = !flag.* and count.* == 0 and !row.open and row.w == 12,
                // What one frame wrote is what the next one reads.
                1 => p.seen_kept = flag.* and count.* == 7 and row.open,
                else => {},
            }
            flag.* = true;
            count.* = 7;
            row.open = true;
            row.w = 3;
            p.kept_word = row.w == 3;
            p.frames += 1;
        }
    };

    var p: Probe = .{};
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&p, Probe.view), .{ .width = 200, .height = 100 });
    defer t.deinit();

    try testing.expect(p.seen_empty);
    t.frame();
    try testing.expect(p.seen_kept);
    try testing.expect(p.kept_word);
}
