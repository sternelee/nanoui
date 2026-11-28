//! The state's memory: a copy and a free for each type a signal holds. A
//! signal's new value is built in the frame's memory and copied into the
//! state's; the value it replaces is retired, and freed when the next frame
//! begins (`State.sweep`), since the frame that set it still reads it.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const types_mod = @import("types.zig");
const emit_mod = @import("emit.zig");

const Types = types_mod.Types;

pub const Mem = struct {
    x: *diag.Ctx,
    types: *const Types,
    /// The types whose copy and free functions the file needs, in order of
    /// first use so a helper is written before the ones that call it.
    needed: std.ArrayList(ast.Type) = .empty,

    pub fn dupe(m: *Mem, ty: ast.Type) diag.Error![]const u8 {
        try m.need(ty);
        return try std.fmt.allocPrint(m.x.a, "dupe{s}", .{try Types.suffix(m.x.a, ty)});
    }

    pub fn free(m: *Mem, ty: ast.Type) diag.Error![]const u8 {
        try m.need(ty);
        return try std.fmt.allocPrint(m.x.a, "free{s}", .{try Types.suffix(m.x.a, ty)});
    }

    fn need(m: *Mem, ty: ast.Type) diag.Error!void {
        for (m.needed.items) |n| if (n.eql(ty)) return;
        try m.needed.append(m.x.a, ty);
        switch (ty) {
            .name => |n| {
                const iface = m.types.find(n) orelse return m.x.fail(0, "no interface named '{s}'", .{n});
                for (iface.fields) |f| if (try m.types.owns(f.ty, f.line)) try m.need(f.ty);
            },
            .array => |el| if (try m.types.owns(el.*, 0)) try m.need(el.*),
            else => {},
        }
    }

    /// The functions, each after the ones it calls.
    pub fn write(m: *Mem, e: *emit_mod.Emit) diag.Error!void {
        var i = m.needed.items.len;
        while (i > 0) {
            i -= 1;
            try m.one(e, m.needed.items[i]);
            try e.line("", .{});
        }
    }

    fn one(m: *Mem, e: *emit_mod.Emit, ty: ast.Type) diag.Error!void {
        const sfx = try Types.suffix(m.x.a, ty);
        switch (ty) {
            .string => {
                try e.line("fn dupe{s}(a: std.mem.Allocator, v: []const u8) std.mem.Allocator.Error![]const u8 {{", .{sfx});
                try e.line("    return a.dupe(u8, v);", .{});
                try e.line("}}", .{});
                try e.line("fn free{s}(a: std.mem.Allocator, v: []const u8) void {{", .{sfx});
                try e.line("    a.free(v);", .{});
                try e.line("}}", .{});
            },
            .array => |el| {
                const el_zig = try m.types.zig(el.*, 0);
                const owns_el = try m.types.owns(el.*, 0);
                try e.line("fn dupe{s}(a: std.mem.Allocator, v: []const {s}) std.mem.Allocator.Error![]const {s} {{", .{ sfx, el_zig, el_zig });
                if (owns_el) {
                    try e.line("    const out = try a.alloc({s}, v.len);", .{el_zig});
                    try e.line("    for (v, out) |src, *dst| dst.* = try {s}(a, src);", .{try m.dupe(el.*)});
                    try e.line("    return out;", .{});
                } else try e.line("    return a.dupe({s}, v);", .{el_zig});
                try e.line("}}", .{});
                try e.line("fn free{s}(a: std.mem.Allocator, v: []const {s}) void {{", .{ sfx, el_zig });
                // A string is freed by value, a record by pointer: the free
                // function of a list's element says which.
                if (owns_el) try e.line("    for (v) |{s}item| {s}(a, item);", .{ if (el.* == .string) "" else "*", try m.free(el.*) });
                try e.line("    a.free(v);", .{});
                try e.line("}}", .{});
            },
            .name => |n| {
                const iface = m.types.find(n) orelse return;
                try e.line("fn dupe{s}(a: std.mem.Allocator, v: {s}) std.mem.Allocator.Error!{s} {{", .{ sfx, n, n });
                try e.line("    return .{{", .{});
                for (iface.fields) |f| {
                    if (try m.types.owns(f.ty, f.line)) {
                        try e.line("        .{s} = try {s}(a, v.{s}),", .{ f.name, try m.dupe(f.ty), f.name });
                    } else try e.line("        .{s} = v.{s},", .{ f.name, f.name });
                }
                try e.line("    }};", .{});
                try e.line("}}", .{});
                try e.line("fn free{s}(a: std.mem.Allocator, v: *const {s}) void {{", .{ sfx, n });
                for (iface.fields) |f| {
                    if (!try m.types.owns(f.ty, f.line)) continue;
                    if (f.ty == .name) {
                        try e.line("    {s}(a, &v.{s});", .{ try m.free(f.ty), f.name });
                    } else try e.line("    {s}(a, v.{s});", .{ try m.free(f.ty), f.name });
                }
                try e.line("}}", .{});
            },
            .number, .boolean, .callback, .callback_of, .children => {},
        }
    }
};
