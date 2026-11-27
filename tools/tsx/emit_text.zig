//! Text a widget shows: a `Text`'s or a `Button`'s children as one string,
//! template literals as `tsxFmt`, and strings quoted for Zig.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit_mod = @import("emit.zig");

/// A string a `Text` or a `Button` shows: its children, literal and evaluated.
pub fn title(e: *emit_mod.Emit, j: *ast.Jsx) diag.Error![]const u8 {
    var parts: std.ArrayList(ast.Part) = .empty;
    for (j.children) |child| switch (child) {
        .text => |t| try parts.append(e.x.a, .{ .text = t }),
        .expr => |ex| try parts.append(e.x.a, .{ .expr = ex }),
        .element => return e.x.fail(j.line, "<{s}> holds text, not an element", .{j.name}),
    };
    if (parts.items.len == 1) switch (parts.items[0]) {
        .expr => |ex| return emit_mod.expr(e, ex),
        .text => {},
    };
    return stringFromParts(e, parts.items);
}

/// Text parts as one string: literal parts, and `{expr}` parts formatted.
pub fn stringFromParts(e: *emit_mod.Emit, parts: []ast.Part) diag.Error![]const u8 {
    var any_expr = false;
    for (parts) |p| switch (p) {
        .expr => any_expr = true,
        .text => {},
    };
    if (!any_expr) {
        var text: std.ArrayList(u8) = .empty;
        for (parts) |p| switch (p) {
            .text => |t| try text.appendSlice(e.x.a, t),
            .expr => {},
        };
        return quote(e.x.a, text.items);
    }
    var fmt: std.ArrayList(u8) = .empty;
    var args: std.ArrayList([]const u8) = .empty;
    for (parts) |p| switch (p) {
        .text => |t| {
            for (t) |c| {
                if (c == '{' or c == '}') try fmt.append(e.x.a, c);
                try fmt.append(e.x.a, c);
            }
        },
        .expr => |ex| {
            try fmt.appendSlice(e.x.a, "{}");
            try args.append(e.x.a, try emit_mod.expr(e, ex));
        },
    };
    var tuple: std.ArrayList(u8) = .empty;
    try tuple.appendSlice(e.x.a, ".{ ");
    for (args.items, 0..) |arg, i| {
        if (i > 0) try tuple.appendSlice(e.x.a, ", ");
        try tuple.appendSlice(e.x.a, arg);
    }
    try tuple.appendSlice(e.x.a, " }");
    return std.fmt.allocPrint(e.x.a, "tsxFmt(c, \"{s}\", {s})", .{ fmt.items, tuple.items });
}

pub fn quote(a: std.mem.Allocator, s: []const u8) diag.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.append(a, '"');
    for (s) |c| switch (c) {
        '"' => try out.appendSlice(a, "\\\""),
        '\\' => try out.appendSlice(a, "\\\\"),
        '\n' => try out.appendSlice(a, "\\n"),
        '\t' => try out.appendSlice(a, "\\t"),
        else => try out.append(a, c),
    };
    try out.append(a, '"');
    return out.items;
}

test "a string is quoted for Zig" {
    const testing = std.testing;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    try testing.expectEqualStrings("\"a\\\"b\"", try quote(arena.allocator(), "a\"b"));
}
