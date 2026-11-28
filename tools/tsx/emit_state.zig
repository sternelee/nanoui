//! The state: one struct per interface, and `State` with the signals as
//! fields. A signal that owns memory (a string, a list, a record with such a
//! field) has a setter that copies the new value in and retires the old one;
//! `sweep` frees what was retired when the next frame begins, since the
//! frame that set it still reads the old value.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const types_mod = @import("types.zig");
const emit_mod = @import("emit.zig");

const Emit = emit_mod.Emit;

pub fn interfaces(e: *Emit, list: []const ast.Interface) diag.Error!void {
    for (list, 0..) |iface, i| {
        for (list[0..i]) |other| if (emit_mod.eq(other.name, iface.name)) return e.x.fail(iface.line, "two interfaces named '{s}'", .{iface.name});
        try e.line("/// `{s}`, as the TSX declares it.", .{iface.name});
        try e.line("pub const {s} = struct {{", .{iface.name});
        for (iface.fields) |f| {
            if (f.optional) {
                try e.line("    {s}: ?{s} = null,", .{ f.name, try e.types.zig(f.ty, f.line) });
            } else try e.line("    {s}: {s},", .{ f.name, try e.types.zig(f.ty, f.line) });
        }
        try e.line("}};", .{});
        try e.line("", .{});
    }
}

/// `type Status = "open" | "done"` as a Zig enum: one of a fixed set.
pub fn unions(e: *Emit, list: []const ast.Union) diag.Error!void {
    for (list, 0..) |u, i| {
        for (list[0..i]) |other| if (emit_mod.eq(other.name, u.name)) return e.x.fail(u.line, "two types named '{s}'", .{u.name});
        try e.line("/// `{s}`, as the TSX declares it: one of {s}.", .{ u.name, try valuesText(e.x.a, u.values) });
        try e.line("pub const {s} = enum {{", .{u.name});
        for (u.values) |v| try e.line("    {s},", .{v});
        try e.line("}};", .{});
        try e.line("", .{});
    }
}

fn valuesText(a: std.mem.Allocator, values: []const []const u8) diag.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (values, 0..) |v, i| {
        if (i > 0) try out.appendSlice(a, if (i + 1 == values.len) " or " else ", ");
        try out.appendSlice(a, v);
    }
    return out.items;
}

pub fn state(e: *Emit) diag.Error!void {
    var owned: std.ArrayList(*emit_mod.Signal) = .empty;
    var buffers: std.ArrayList(*emit_mod.Signal) = .empty;
    for (e.signals.items) |*s| {
        if (s.owned) try owned.append(e.x.a, s);
        if (s.text_buffer) try buffers.append(e.x.a, s);
    }
    const a = e.x.a;

    if (owned.items.len > 0) {
        try e.line("/// What a setter replaced, freed by `sweep` at the next frame's start:", .{});
        try e.line("/// the frame that set it may still read the old value.", .{});
        try e.line("const Retired = union(enum) {{", .{});
        var tags: std.ArrayList([]const u8) = .empty;
        for (owned.items) |s| {
            const tag = try tagOf(e, s.ty);
            var dup = false;
            for (tags.items) |t| if (emit_mod.eq(t, tag)) {
                dup = true;
            };
            if (dup) continue;
            try tags.append(a, tag);
            try e.line("    {s}: {s},", .{ tag, try e.types.zig(s.ty, 0) });
        }
        try e.line("}};", .{});
        try e.line("", .{});
    }

    try e.line("/// The state the view's signals live in. Its lists and strings are its", .{});
    try e.line("/// own memory: `State.init` makes one, `deinit` frees it.", .{});
    try e.line("pub const State = struct {{", .{});
    e.indent += 1;
    try e.line("gpa: std.mem.Allocator,", .{});
    // The app's toast stack, when the view can push one or draw it.
    if (e.toasts) try e.line("toasts: kit.toast.Toaster = .{{ .gpa = undefined }},", .{});
    // A dock keeps its panels and its layout: what `<DockArea>` draws.
    if (e.dock_used) try e.line("dock: kit.dock_area.Area = .{{}},", .{});
    for (e.signals.items) |s| {
        const init = if (s.text_buffer) ".{}" else if (s.owned) try zeroOf(e, s.ty) else s.init;
        try e.line("{s}: {s} = {s},", .{ s.name, s.zig_type, init });
    }
    if (owned.items.len > 0) try e.line("retired: std.ArrayList(Retired) = .empty,", .{});
    try e.line("", .{});

    try e.line("pub fn init(gpa: std.mem.Allocator) State {{", .{});
    e.indent += 1;
    // A toaster's allocator is set, so `s` is written to even when nothing
    // else in the file is.
    var sets = e.toasts or e.dock_used;
    for (owned.items) |s| if (!try isEmptyLiteral(s.first.?)) {
        sets = true;
    };
    for (buffers.items) |s| if (!try isEmptyLiteral(s.first.?)) {
        sets = true;
    };
    if (sets) try e.line("var s: State = .{{ .gpa = gpa }};", .{}) else try e.line("const s: State = .{{ .gpa = gpa }};", .{});
    if (e.toasts) try e.line("s.toasts.gpa = gpa;", .{});
    const alloc = e.alloc;
    e.alloc = "gpa";
    e.static_ctx = true;
    for (owned.items) |s| {
        if (try isEmptyLiteral(s.first.?)) continue;
        try e.line("s.{s}({s});", .{ s.setter, try emit_mod.exprAs(e, s.first.?, s.ty) });
    }
    for (buffers.items) |s| {
        if (try isEmptyLiteral(s.first.?)) continue;
        try e.line("s.{s}.set({s});", .{ s.name, try emit_mod.exprAs(e, s.first.?, .string) });
    }
    e.alloc = alloc;
    e.static_ctx = false;
    try e.line("return s;", .{});
    e.indent -= 1;
    try e.line("}}", .{});
    try e.line("", .{});

    try e.line("pub fn deinit(s: *State) void {{", .{});
    e.indent += 1;
    if (!e.toasts and owned.items.len == 0 and buffers.items.len == 0) try e.line("_ = s;", .{});
    for (owned.items) |s| try e.line("{s}(s.gpa, {s}s.{s});", .{ try e.mem.free(s.ty), if (s.ty == .name) "&" else "", s.name });
    for (buffers.items) |s| try e.line("s.{s}.deinit();", .{s.name});
    if (e.toasts) try e.line("s.toasts.deinit();", .{});
    if (owned.items.len > 0) {
        try e.line("s.sweep();", .{});
        try e.line("s.retired.deinit(s.gpa);", .{});
    }
    e.indent -= 1;
    try e.line("}}", .{});
    try e.line("", .{});

    if (owned.items.len > 0) {
        try e.line("/// Frees what the setters retired since the last frame.", .{});
        try e.line("fn sweep(s: *State) void {{", .{});
        e.indent += 1;
        try e.line("for (s.retired.items) |r| switch (r) {{", .{});
        var seen: std.ArrayList([]const u8) = .empty;
        for (owned.items) |s| {
            const tag = try tagOf(e, s.ty);
            var dup = false;
            for (seen.items) |t| if (emit_mod.eq(t, tag)) {
                dup = true;
            };
            if (dup) continue;
            try seen.append(e.x.a, tag);
            try e.line("    .{s} => |v| {s}(s.gpa, v),", .{ tag, try e.mem.free(s.ty) });
        }
        try e.line("}};", .{});
        try e.line("s.retired.clearRetainingCapacity();", .{});
        e.indent -= 1;
        try e.line("}}", .{});
        try e.line("", .{});
        try e.line("fn retire(s: *State, r: Retired) void {{", .{});
        e.indent += 1;
        try e.line("s.retired.append(s.gpa, r) catch {{", .{});
        try e.line("    switch (r) {{", .{});
        var seen2: std.ArrayList([]const u8) = .empty;
        for (owned.items) |s| {
            const tag = try tagOf(e, s.ty);
            var dup = false;
            for (seen2.items) |t| if (emit_mod.eq(t, tag)) {
                dup = true;
            };
            if (dup) continue;
            try seen2.append(e.x.a, tag);
            try e.line("        .{s} => |v| {s}(s.gpa, v),", .{ tag, try e.mem.free(s.ty) });
        }
        try e.line("    }}", .{});
        try e.line("}};", .{});
        e.indent -= 1;
        try e.line("}}", .{});
        try e.line("", .{});
    }

    for (owned.items, 0..) |s, i| {
        try e.line("/// `.{s}.set(…)`: the new value is copied into the state's memory,", .{s.name});
        try e.line("/// and the one it replaces is retired.", .{});
        try e.line("pub fn {s}(s: *State, v: {s}) void {{", .{ s.setter, try e.types.zig(s.ty, 0) });
        e.indent += 1;
        try e.line("const copy = {s}(s.gpa, v) catch return;", .{try e.mem.dupe(s.ty)});
        try e.line("s.retire(.{{ .{s} = s.{s} }});", .{ try tagOf(e, s.ty), s.name });
        try e.line("s.{s} = copy;", .{s.name});
        e.indent -= 1;
        try e.line("}}", .{});
        if (i + 1 < owned.items.len) try e.line("", .{});
    }

    e.indent -= 1;
    try e.line("}};", .{});
    try e.line("", .{});
}

fn tagOf(e: *Emit, ty: ast.Type) diag.Error![]const u8 {
    return types_mod.snake(e.x.a, try types_mod.Types.suffix(e.x.a, ty));
}

/// The zero of a type, as a field's default: `""`, `&.{}`, or a record of
/// its fields' zeros.
pub fn zeroOf(e: *Emit, ty: ast.Type) diag.Error![]const u8 {
    return switch (ty) {
        .number => "0",
        .boolean => "false",
        .string => "\"\"",
        .array => "&.{}",
        .name => |n| blk: {
            if (types_mod.isPrimitive(n)) break :blk "0";
            if (e.types.unionValues(n)) |values| {
                if (values.len == 0) break :blk e.x.fail(0, "'{s}' has no values", .{n});
                break :blk try std.fmt.allocPrint(e.x.a, ".{s}", .{values[0]});
            }
            const iface = e.types.find(n) orelse break :blk e.x.fail(0, "no interface named '{s}'", .{n});
            var out: std.ArrayList(u8) = .empty;
            try out.appendSlice(e.x.a, ".{");
            for (iface.fields, 0..) |f, i| {
                if (i > 0) try out.appendSlice(e.x.a, ",");
                try out.print(e.x.a, " .{s} = {s},", .{ f.name, try zeroOf(e, f.ty) });
            }
            try out.appendSlice(e.x.a, " }");
            break :blk out.items;
        },
        .callback => ".null",
        .callback_of => ".null",
        .children => ".{}",
    };
}

fn isEmptyLiteral(ex: *ast.Expr) diag.Error!bool {
    return switch (ex.kind) {
        .string => |s| s.len == 0,
        .array => |items| items.len == 0,
        .object => false,
        else => false,
    };
}
