//! Expressions: what a value is written as in Zig, and its type when the
//! view knows one (`typeOf`), and the type a literal takes from its context
//! (`exprAs`).
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit_mod = @import("emit.zig");
const list_emit = @import("emit_list.zig");
const text_emit = @import("emit_text.zig");
const toast_emit = @import("emit_toast.zig");

const Emit = emit_mod.Emit;
const Binding = emit_mod.Binding;
const eq = emit_mod.eq;
const quote = emit_mod.quote;
const signalRead = emit_mod.signalRead;

pub fn typeOf(e: *Emit, ex: *ast.Expr) ?ast.Type {
    return switch (ex.kind) {
        .number, .decimal => .number,
        .string, .template => .string,
        .boolean => .boolean,
        .ident => |n| blk: {
            if (e.signal(n)) |s| break :blk s.ty;
            if (e.lookup(n)) |b| break :blk b.ty;
            break :blk null;
        },
        .member => |m| blk: {
            const ot = typeOf(e, m.obj) orelse break :blk null;
            break :blk switch (ot) {
                .array => if (eq(m.name, "length")) .number else null,
                .string => if (eq(m.name, "length")) .number else null,
                .name => |n| e.types.field(n, m.name),
                else => null,
            };
        },
        .index => |i| blk: {
            const ot = typeOf(e, i.obj) orelse break :blk null;
            break :blk ot.elem();
        },
        .binary => |b| if (compare(b.op)) .boolean else .number,
        .unary => |u| if (u.op == .not) .boolean else .number,
        .ternary => |t| typeOf(e, t.t),
        .assign => |asg| typeOf(e, asg.value),
        .call => |c| blk: {
            if (c.callee.kind == .ident) break :blk typeOf(e, c.callee);
            if (c.callee.kind == .member) {
                const m = c.callee.kind.member;
                if (eq(m.name, "filter") or eq(m.name, "map")) break :blk typeOf(e, m.obj);
                const ot = typeOf(e, m.obj) orelse break :blk null;
                if (ot == .string) break :blk stringMethodType(m.name);
                break :blk null;
            }
            break :blk null;
        },
        else => null,
    };
}

fn compare(op: ast.Bin) bool {
    return switch (op) {
        .eq, .ne, .lt, .le, .gt, .ge => true,
        else => false,
    };
}

/// An expression where its context says the type: a record or a list
/// literal takes it, and so does a `.map` or `.filter` that builds one.
pub fn exprAs(e: *Emit, ex: *ast.Expr, ty: ?ast.Type) diag.Error![]const u8 {
    if (ex.kind == .null) return "null";
    if (ty) |t| if (t == .name) if (e.types.unionValues(t.name)) |values| {
        // A string is one of the union's values; a value of the union itself
        // (`t.status`) is already one.
        if (typeOf(e, ex)) |vt| if (vt.eql(t)) return expr(e, ex);
        if (ex.kind != .string) return e.x.fail(ex.line, "a {s} is one of its values, written as a string", .{t.name});
        return tagOf(e, values, t.name, ex);
    };
    switch (ex.kind) {
        .object => return list_emit.objectLiteral(e, ex, ty orelse return e.x.fail(ex.line, "a record literal needs a type: give it to a signal, a typed const, or a list of records", .{})),
        .array => return list_emit.arrayLiteral(e, ex.kind.array, ty orelse return e.x.fail(ex.line, "an array literal needs a type: a signal's type or a typed const says it", .{})),
        .ternary => |t| return std.fmt.allocPrint(e.x.a, "(if {s} {s} else {s})", .{ try cond(e, t.cond), try exprAs(e, t.t, ty), try exprAs(e, t.f, ty) }),
        .call => |c| {
            if (c.callee.kind == .member and (eq(c.callee.kind.member.name, "filter") or eq(c.callee.kind.member.name, "map"))) {
                if (ty) |t| if (t.elem()) |el| return list_emit.listCall(e, ex, el);
            }
        },
        else => {},
    }
    return expr(e, ex);
}

/// A name the call site holds, while a callback body is being probed.
pub fn callerBinding(e: *Emit, name: []const u8) ?Binding {
    if (!e.probing) return null;
    for (e.caller_scopes) |*scope| if (scope.get(name)) |b| return b;
    return null;
}

/// Whether a name in scope is the component's own prop (`p.…`), which a
/// callback's function cannot see.
pub fn isProp(b: Binding) bool {
    return std.mem.startsWith(u8, b.text, "p.");
}

/// A prop a callback reads, recorded as something its call site copies into
/// the callback's context; the name is what the function reads it as.
pub fn capture(e: *Emit, name: []const u8, b: Binding) diag.Error![]const u8 {
    if (b.ty == null) return e.x.fail(0, "'{s}' has no type to capture: give it one", .{name});
    const ty = b.ty.?;
    if (ty == .name and e.types.find(ty.name) == null and e.types.unionValues(ty.name) == null) {
        return e.x.fail(0, "'{s}' is a {s}, which a callback cannot carry", .{ name, ty.name });
    }
    for (e.probe_found.items) |known| if (eq(known.text, name)) return name;
    try e.probe_found.append(e.x.a, .{ .text = name, .ty = ty });
    return name;
}

pub fn expr(e: *Emit, ex: *ast.Expr) diag.Error![]const u8 {
    const a = e.x.a;
    switch (ex.kind) {
        .null => return "null",
        .number => |n| return std.fmt.allocPrint(a, "{}", .{n}),
        .decimal => |d| return std.fmt.allocPrint(a, "{d}", .{d}),
        .string => |s| return quote(a, s),
        .boolean => |b| return if (b) "true" else "false",
        .ident => |name| {
            if (e.lookup(name)) |b| {
                // A callback's function is written outside the component it
                // came from: a prop it reads is captured, not `p.…`.
                if (e.probing and isProp(b)) return capture(e, name, b);
                if (b.ty != null and (b.ty.? == .callback or b.ty.? == .callback_of)) return e.x.fail(ex.line, "'{s}' is a callback: call it, {s}()", .{ name, name });
                return b.text;
            }
            if (e.signal(name)) |s| return signalRead(a, s);
            if (e.local_state.get(name) != null) return name;
            if (isNamespace(name)) return name;
            for (e.imports) |imp_name| if (std.mem.eql(u8, imp_name, name)) return name;
            // A callback's function is written outside the component and the
            // call site it came from: what it reads there is captured.
            if (callerBinding(e, name)) |b| return capture(e, name, b);
            return e.x.fail(ex.line, "unknown name '{s}': a view reads its signals and locals", .{name});
        },
        .member => |m| {
            const obj = try expr(e, m.obj);
            if (typeOf(e, m.obj)) |ot| {
                // A length reads as a number, which `number` prose is: i32.
                if ((ot == .array or ot == .string) and eq(m.name, "length")) return std.fmt.allocPrint(a, "@as(i32, @intCast({s}.len))", .{obj});
                if (ot == .name and e.types.field(ot.name, m.name) == null) {
                    return e.x.fail(ex.line, "'{s}' has no field '{s}'", .{ ot.name, m.name });
                }
                if (ot == .name and e.types.optional(ot.name, m.name)) {
                    return std.fmt.allocPrint(a, "{s}.{s}", .{ obj, m.name });
                }
            }
            return std.fmt.allocPrint(a, "{s}.{s}", .{ obj, m.name });
        },
        .index => |i| {
            // An index is a `usize`; a number is an `i32`.
            const idx = try expr(e, i.idx);
            const it = typeOf(e, i.idx);
            const text = if (it != null and it.? == .number and i.idx.kind != .number) try std.fmt.allocPrint(a, "@intCast({s})", .{idx}) else idx;
            return std.fmt.allocPrint(a, "{s}[{s}]", .{ try expr(e, i.obj), text });
        },
        .call => |c| {
            if (c.callee.kind == .ident) {
                const name = c.callee.kind.ident;
                if (e.signal(name)) |s| {
                    if (c.args.len != 0) return e.x.fail(ex.line, "'{s}()' reads a signal: it takes no arguments", .{name});
                    return signalRead(a, s);
                }
                if (e.local_state.get(name)) |ls| {
                    _ = ls;
                    if (c.args.len == 0) return std.fmt.allocPrint(a, "{s}.*", .{name});
                    return e.x.fail(ex.line, "'{s}' is local state: read it with {s}(), write with {s}.set() or {s}.update()", .{ name, name, name, name });
                }
                for (e.imports) |imp_name| {
                    if (std.mem.eql(u8, imp_name, name)) {
                        var ab: std.ArrayList(u8) = .empty;
                        for (c.args, 0..) |arg, i| {
                            if (i > 0) try ab.appendSlice(a, ", ");
                            try ab.appendSlice(a, try expr(e, arg));
                        }
                        return std.fmt.allocPrint(a, "{s}({s})", .{ name, ab.items });
                    }
                }
                if (e.lookup(name) orelse callerBinding(e, name)) |b| {
                    const captured = e.lookup(name) == null;
                    const text = if (captured) try capture(e, name, b) else b.text;
                    if (b.ty != null and b.ty.? == .callback) {
                        if (c.args.len != 0) return e.x.fail(ex.line, "'{s}' is a callback: it takes no arguments", .{name});
                        return std.fmt.allocPrint(a, "{s}.call(s, c)", .{text});
                    }
                    if (b.ty != null and b.ty.? == .callback_of) {
                        const at = b.ty.?.callback_of.*;
                        if (c.args.len != 1) return e.x.fail(ex.line, "'{s}' is a callback: call it with the value it takes", .{name});
                        return std.fmt.allocPrint(a, "{s}.call(s, c, {s})", .{ text, try exprAs(e, c.args[0], at) });
                    }
                }
                if (e.isComponent(name)) return e.x.fail(ex.line, "'{s}' is a component: write <{s} />", .{ name, name });
                // `toast(…)` is the app's own: a push onto the stack a
                // `<Toaster>` draws, in any function a view runs.
                if (eq(name, "toast")) return toast_emit.push(e, ex);
                return e.x.fail(ex.line, "no function '{s}' here", .{name});
            }
            if (c.callee.kind == .member) {
                const m = c.callee.kind.member;
                if (m.obj.kind == .ident and isNamespace(m.obj.kind.ident)) {
                    var ab: std.ArrayList(u8) = .empty;
                    for (c.args, 0..) |arg, i| {
                        if (i > 0) try ab.appendSlice(a, ", ");
                        try ab.appendSlice(a, try expr(e, arg));
                    }
                    return std.fmt.allocPrint(a, "{s}.{s}({s})", .{ m.obj.kind.ident, m.name, ab.items });
                }
                if (m.obj.kind == .ident) {
                    for (e.imports) |imp_name| if (std.mem.eql(u8, imp_name, m.obj.kind.ident)) {
                        var ab: std.ArrayList(u8) = .empty;
                        for (c.args, 0..) |arg, i| {
                            if (i > 0) try ab.appendSlice(a, ", ");
                            try ab.appendSlice(a, try expr(e, arg));
                        }
                        return std.fmt.allocPrint(a, "{s}.{s}({s})", .{ m.obj.kind.ident, m.name, ab.items });
                    };
                }
                if (eq(m.name, "filter") or eq(m.name, "map")) {
                    const ot = typeOf(e, m.obj) orelse return e.x.fail(ex.line, "a list needs a type before it can be {s}ped: a typed signal's", .{m.name});
                    const el = ot.elem() orelse return e.x.fail(ex.line, "'.{s}()' is for lists", .{m.name});
                    return list_emit.listCall(e, ex, el);
                }
                if (typeOf(e, m.obj) != null and typeOf(e, m.obj).? == .string) {
                    return stringMethod(e, ex, m, c.args);
                }
                if (stringMethodType(m.name) != null) return e.x.fail(ex.line, "'.{s}()' is not a string method here: it reads a string", .{m.name});
            }
            return e.x.fail(ex.line, "this call has no rendering in a view", .{});
        },
        .unary => |u| return switch (u.op) {
            .not => std.fmt.allocPrint(a, "!{s}", .{try operand(e, u.val)}),
            .neg => std.fmt.allocPrint(a, "-{s}", .{try operand(e, u.val)}),
            .pos => expr(e, u.val),
        },
        .binary => |b| {
            const l = try expr(e, b.l);
            const r = try expr(e, b.r);
            const lt = typeOf(e, b.l);
            const rt = typeOf(e, b.r);
            if (b.op == .or_ and (rt == null or rt.? != .boolean)) {
                return std.fmt.allocPrint(a, "({s} orelse {s})", .{ l, r });
            }
            if (b.op == .eq or b.op == .ne) {
                if (unionSide(e, b.l, b.r)) |tag| {
                    const value = if (tag.left) l else r;
                    const op: []const u8 = if (b.op == .eq) "==" else "!=";
                    return std.fmt.allocPrint(a, "({s} {s} .{s})", .{ value, op, tag.value });
                }
            }
            const strings = (lt != null and lt.? == .string) or (rt != null and rt.? == .string);
            if (strings and (b.op == .eq or b.op == .ne)) {
                const eql = try std.fmt.allocPrint(a, "(std.mem.eql(u8, {s}, {s}))", .{ l, r });
                return if (b.op == .eq) eql else try std.fmt.allocPrint(a, "(!std.mem.eql(u8, {s}, {s}))", .{ l, r });
            }
            return std.fmt.allocPrint(a, "({s} {s} {s})", .{ l, binOp(b.op), r });
        },
        .ternary => |t| return std.fmt.allocPrint(a, "(if {s} {s} else {s})", .{ try cond(e, t.cond), try expr(e, t.t), try expr(e, t.f) }),
        .assign => return e.x.fail(ex.line, "an assignment is a statement: write it on a line of its own", .{}),
        .template => |parts| return text_emit.stringFromParts(e, parts),
        .array => return e.x.fail(ex.line, "an array literal needs a type: a signal's type or a typed const says it", .{}),
        .object => return e.x.fail(ex.line, "a record literal needs a type: give it to a signal, a typed const, or a list of records", .{}),
        .arrow => return e.x.fail(ex.line, "a function is a handler, not a value", .{}),
        .jsx => return e.x.fail(ex.line, "an element is written as a child or returned, not used as a value", .{}),
    }
}

/// A unary's operand, in parentheses when it is itself an operation.
fn operand(e: *Emit, ex: *ast.Expr) diag.Error![]const u8 {
    return switch (ex.kind) {
        .binary, .ternary => expr(e, ex),
        .unary => std.fmt.allocPrint(e.x.a, "({s})", .{try expr(e, ex)}),
        else => cond(e, ex),
    };
}

/// A condition as `if` wants it: binary, unary and ternary expressions
/// already come in their own parentheses, everything else gets a pair.
pub fn cond(e: *Emit, ex: *ast.Expr) diag.Error![]const u8 {
    const text = try expr(e, ex);
    return switch (ex.kind) {
        .binary, .ternary => text,
        else => std.fmt.allocPrint(e.x.a, "({s})", .{text}),
    };
}

/// The names a view reaches the framework through, written as they are:
/// `motion.fadeIn(c)`, `ui.div(c)`, `std.mem.eql(…)`.
pub fn isNamespace(name: []const u8) bool {
    const table = [_][]const u8{ "motion", "ui", "std", "nanoui" };
    for (table) |n| if (eq(n, name)) return true;
    return false;
}

/// A union's value as an enum tag: `"open"` where a `Status` is expected.
fn tagOf(e: *Emit, values: []const []const u8, name: []const u8, ex: *ast.Expr) diag.Error![]const u8 {
    const v = ex.kind.string;
    for (values) |known| if (std.mem.eql(u8, known, v)) return std.fmt.allocPrint(e.x.a, ".{s}", .{v});
    return e.x.fail(ex.line, "\"{s}\" is not a {s}: one of its values", .{ v, name });
}

/// The tag a union's value compares against: `s.status === "open"` is
/// `s.status == .open`.
const Union = struct { left: bool, value: []const u8 };

fn unionSide(e: *Emit, l: *ast.Expr, r: *ast.Expr) ?Union {
    if (r.kind == .string) if (typeOf(e, l)) |lt| if (lt == .name) if (e.types.unionValues(lt.name)) |values| {
        for (values) |v| if (std.mem.eql(u8, v, r.kind.string)) return .{ .left = true, .value = v };
        return null;
    };
    if (l.kind == .string) if (typeOf(e, r)) |rt| if (rt == .name) if (e.types.unionValues(rt.name)) |values| {
        for (values) |v| if (std.mem.eql(u8, v, l.kind.string)) return .{ .left = false, .value = v };
        return null;
    };
    return null;
}

/// A union's case in a switch: `case "open":` is `.open`.
pub fn caseTag(e: *Emit, values: []const []const u8, ex: *ast.Expr) diag.Error![]const u8 {
    return tagOf(e, values, "value", ex);
}

/// What a string method returns: a string, a boolean, or a number.
fn stringMethodType(name: []const u8) ?ast.Type {
    if (eq(name, "trim") or eq(name, "trimStart") or eq(name, "trimEnd") or eq(name, "toUpperCase") or eq(name, "toLowerCase") or eq(name, "slice") or eq(name, "concat")) return .string;
    if (eq(name, "startsWith") or eq(name, "endsWith") or eq(name, "includes")) return .boolean;
    if (eq(name, "indexOf")) return .number;
    return null;
}

/// A method on a string, as the standard library writes it.
fn stringMethod(e: *Emit, ex: *ast.Expr, m: @FieldType(ast.Expr.Kind, "member"), args: []*ast.Expr) diag.Error![]const u8 {
    const a = e.x.a;
    const obj = try expr(e, m.obj);
    const call = struct {
        fn one(ee: *Emit, ax: *ast.Expr, what: []const u8) diag.Error![]const u8 {
            if (ax.kind == .call and ax.kind.call.args.len != 1) return ee.x.fail(ax.line, "'.{s}()' takes one string", .{what});
            return expr(ee, ax);
        }
    };
    if (eq(m.name, "trim")) {
        if (args.len != 0) return e.x.fail(ex.line, "'.trim()' takes no arguments", .{});
        return std.fmt.allocPrint(a, "std.mem.trim(u8, {s}, \" \\t\\r\\n\")", .{obj});
    }
    if (eq(m.name, "trimStart")) {
        if (args.len != 0) return e.x.fail(ex.line, "'.trimStart()' takes no arguments", .{});
        return std.fmt.allocPrint(a, "std.mem.trimStart(u8, {s}, \" \\t\\r\\n\")", .{obj});
    }
    if (eq(m.name, "trimEnd")) {
        if (args.len != 0) return e.x.fail(ex.line, "'.trimEnd()' takes no arguments", .{});
        return std.fmt.allocPrint(a, "std.mem.trimEnd(u8, {s}, \" \\t\\r\\n\")", .{obj});
    }
    if (eq(m.name, "toUpperCase") or eq(m.name, "toLowerCase")) {
        if (args.len != 0) return e.x.fail(ex.line, "'.{s}()' takes no arguments", .{m.name});
        const helper = if (eq(m.name, "toUpperCase")) "tsxUpper" else "tsxLower";
        return std.fmt.allocPrint(a, "{s}(c, {s})", .{ helper, obj });
    }
    if (eq(m.name, "startsWith") or eq(m.name, "endsWith") or eq(m.name, "includes") or eq(m.name, "indexOf")) {
        if (args.len != 1) return e.x.fail(ex.line, "'.{s}()' takes one string", .{m.name});
        const arg = try call.one(e, args[0], m.name);
        if (eq(m.name, "startsWith")) return std.fmt.allocPrint(a, "std.mem.startsWith(u8, {s}, {s})", .{ obj, arg });
        if (eq(m.name, "endsWith")) return std.fmt.allocPrint(a, "std.mem.endsWith(u8, {s}, {s})", .{ obj, arg });
        if (eq(m.name, "includes")) return std.fmt.allocPrint(a, "(std.mem.indexOf(u8, {s}, {s}) != null)", .{ obj, arg });
        return std.fmt.allocPrint(a, "tsxIndexOf({s}, {s})", .{ obj, arg });
    }
    if (eq(m.name, "slice")) {
        if (args.len != 1 and args.len != 2) return e.x.fail(ex.line, "'.slice()' takes one or two numbers", .{});
        const from = try expr(e, args[0]);
        const to = if (args.len == 2) try expr(e, args[1]) else "-1";
        return std.fmt.allocPrint(a, "tsxSlice({s}, {s}, {s})", .{ obj, from, to });
    }
    if (eq(m.name, "concat")) {
        if (args.len != 1) return e.x.fail(ex.line, "'.concat()' takes one string", .{});
        return std.fmt.allocPrint(a, "tsxFmt(c, \"{s}{{}}\", .{{ {s}, {s} }})", .{ "{s}", obj, try expr(e, args[0]) });
    }
    return e.x.fail(ex.line, "'.{s}()' is not a string method here: trim, toUpperCase, toLowerCase, startsWith, endsWith, includes, indexOf, slice and concat", .{m.name});
}

fn binOp(op: ast.Bin) []const u8 {
    return switch (op) {
        .add => "+",
        .sub => "-",
        .mul => "*",
        .div => "/",
        .mod => "%",
        .eq => "==",
        .ne => "!=",
        .lt => "<",
        .le => "<=",
        .gt => ">",
        .ge => ">=",
        .and_ => "and",
        .or_ => "or",
    };
}
