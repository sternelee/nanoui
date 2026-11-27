//! What the TSX compiler reports: one message with the line it is on. The CLI
//! adds the file's name; tests read `msg` directly.
const std = @import("std");

/// What compiling can fail with.
pub const Error = error{Syntax} || std.mem.Allocator.Error;

pub const Ctx = struct {
    a: std.mem.Allocator,
    msg: []const u8 = "",
    line: u32 = 0,

    /// The one error a compile reports, at `line`.
    pub fn fail(x: *Ctx, line: u32, comptime fmt: []const u8, args: anytype) error{Syntax} {
        x.msg = std.fmt.allocPrint(x.a, fmt, args) catch "out of memory";
        x.line = line;
        return error.Syntax;
    }
};
