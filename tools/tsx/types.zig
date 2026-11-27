//! TS types as Zig writes them, and which of them own memory: a string, a
//! list, or a struct holding either is allocated in the state's allocator,
//! and the state frees it (`emit_mem.zig` writes the copies and frees).
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");

pub const Types = struct {
    x: *diag.Ctx,
    interfaces: []const ast.Interface = &.{},
    unions: []const ast.Union = &.{},

    /// The values of the union a type names, if it names one.
    pub fn unionValues(t: *const Types, name: []const u8) ?[]const []const u8 {
        for (t.unions) |u| if (std.mem.eql(u8, u.name, name)) return u.values;
        return null;
    }

    pub fn find(t: *const Types, name: []const u8) ?*const ast.Interface {
        for (t.interfaces) |*i| if (std.mem.eql(u8, i.name, name)) return i;
        return null;
    }

    pub fn field(t: *const Types, iface: []const u8, name: []const u8) ?ast.Type {
        const i = t.find(iface) orelse return null;
        for (i.fields) |f| if (std.mem.eql(u8, f.name, name)) return f.ty;
        return null;
    }

    /// Whether `iface.name` is an optional field.
    pub fn optional(t: *const Types, iface: []const u8, name: []const u8) bool {
        const i = t.find(iface) orelse return false;
        for (i.fields) |f| if (std.mem.eql(u8, f.name, name) and f.optional) return true;
        return false;
    }

    /// The Zig type: `number` is `i32`, `string` is `[]const u8`, `Task[]`
    /// is `[]const Task`.
    pub fn zig(t: *const Types, ty: ast.Type, line: u32) diag.Error![]const u8 {
        return switch (ty) {
            .number => "i32",
            .string => "[]const u8",
            .boolean => "bool",
            .name => |n| blk: {
                if (isPrimitive(n)) break :blk n;
                if (t.unionValues(n) != null) break :blk n;
                if (t.find(n) == null) break :blk t.x.fail(line, "no interface or union named '{s}': declare it, or the type is not in the subset", .{n});
                break :blk n;
            },
            .array => |el| blk: {
                if (el.* == .array) break :blk t.x.fail(line, "a list of lists: nest it in an interface instead", .{});
                break :blk try std.fmt.allocPrint(t.x.a, "[]const {s}", .{try t.zig(el.*, line)});
            },
            .callback => t.x.fail(line, "a callback is a component's prop, not a field's type", .{}),
            .callback_of => t.x.fail(line, "a callback is a component's prop, not a field's type", .{}),
            .children => "Callback",
        };
    }

    /// Whether a value of this type holds memory the state allocated: a
    /// string, a list (its backing array), or a struct with such a field.
    pub fn owns(t: *const Types, ty: ast.Type, line: u32) diag.Error!bool {
        return t.ownsInner(ty, line, &.{});
    }

    fn ownsInner(t: *const Types, ty: ast.Type, line: u32, visiting: []const []const u8) diag.Error!bool {
        return switch (ty) {
            .number, .boolean => false,
            .string, .array => true,
            .callback => false,
            .callback_of => false,
            .children => false,
            .name => |n| blk: {
                if (isPrimitive(n) or t.unionValues(n) != null) break :blk false;
                for (visiting) |v| if (std.mem.eql(u8, v, n)) break :blk t.x.fail(line, "'{s}' holds itself by value: a tree holds its children in a list", .{n});
                const iface = t.find(n) orelse break :blk t.x.fail(line, "no interface named '{s}'", .{n});
                var seen = try t.x.a.alloc([]const u8, visiting.len + 1);
                @memcpy(seen[0..visiting.len], visiting);
                seen[visiting.len] = n;
                for (iface.fields) |f| if (try t.ownsInner(f.ty, f.line, seen)) break :blk true;
                break :blk false;
            },
        };
    }

    /// The helper functions' suffix: `Str`, `I32List`, `Task`, `TaskList`.
    pub fn suffix(a: std.mem.Allocator, ty: ast.Type) diag.Error![]const u8 {
        return switch (ty) {
            .number => "I32",
            .string => "Str",
            .boolean => "Bool",
            .name => |n| n,
            .array => |el| try std.fmt.allocPrint(a, "{s}List", .{try suffix(a, el.*)}),
            .callback => "Callback",
            .callback_of => |t| try std.fmt.allocPrint(a, "Callback{s}", .{try suffix(a, t.*)}),
            .children => "Callback",
        };
    }

    /// The struct a callback prop's type names: `Callback`, or
    /// `CallbackTask` for `(t: Task) => void`.
    pub fn callbackName(self: *const Types, a: std.mem.Allocator, ty: ast.Type) diag.Error![]const u8 {
        _ = self;
        return switch (ty) {
            .callback_of => |inner| std.fmt.allocPrint(a, "Callback{s}", .{try suffix(a, inner.*)}),
            else => "Callback",
        };
    }
};

/// `done_count` → `DoneCount`: a setter's or a helper's name.
pub fn pascal(a: std.mem.Allocator, name: []const u8) diag.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var up = true;
    for (name) |c| {
        if (c == '_') {
            up = true;
            continue;
        }
        try out.append(a, if (up) std.ascii.toUpper(c) else c);
        up = false;
    }
    return out.items;
}

/// `TaskList` → `task_list`: a retired value's tag.
pub fn snake(a: std.mem.Allocator, name: []const u8) diag.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (name, 0..) |c, i| {
        if (std.ascii.isUpper(c)) {
            if (i > 0) try out.append(a, '_');
            try out.append(a, std.ascii.toLower(c));
        } else try out.append(a, c);
    }
    return out.items;
}

/// A primitive Zig type written directly: `i32`, `i64`, `f32`, `f64`, …
pub fn isPrimitive(name: []const u8) bool {
    const table = [_][]const u8{
        "i8",    "i16", "i32", "i64", "i128",
        "u8",    "u16", "u32", "u64", "u128",
        "usize", "f16", "f32", "f64", "f128",
    };
    for (table) |t| if (std.mem.eql(u8, t, name)) return true;
    return false;
}
