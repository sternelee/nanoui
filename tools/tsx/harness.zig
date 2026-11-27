//! The shared harness of the compiler's tests: one test's arena, the
//! compiler's context over it, and a substring check.
const std = @import("std");
const testing = std.testing;
const diag = @import("diag.zig");

/// One test's memory: an arena, and the compiler's context over it. The
/// context is made after the arena is in place, so its allocator points at
/// this arena, never at a copy of it.
pub const Case = struct {
    arena: std.heap.ArenaAllocator,

    pub fn init() Case {
        return .{ .arena = std.heap.ArenaAllocator.init(testing.allocator) };
    }

    pub fn ctx(c: *Case) diag.Ctx {
        return .{ .a = c.arena.allocator() };
    }
};

pub fn has(haystack: []const u8, needle: []const u8) bool {
    return std.mem.indexOf(u8, haystack, needle) != null;
}
