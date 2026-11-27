//! Statements: what a view does between its elements, and a signal written
//! (`count.set(x)`, `count.update(n => …)`) or a local held in `useState`.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit_mod = @import("emit.zig");
const signals_mod = @import("emit_signals.zig");
const props_mod = @import("emit_props.zig");
const jsx_emit = @import("emit_jsx.zig");

const Emit = emit_mod.Emit;
const Signal = emit_mod.Signal;
const eq = emit_mod.eq;
const expr = emit_mod.expr;
const exprAs = emit_mod.exprAs;
const cond = emit_mod.cond;
const typeOf = emit_mod.typeOf;
const caseTag = emit_mod.caseTag;
const signalCall = signals_mod.signalCall;
const numberLiteral = emit_mod.numberLiteral;
const localFunction = props_mod.localFunction;
const handler = props_mod.handler;

pub fn stmt(e: *Emit, s: *ast.Stmt) diag.Error!void {
    switch (s.kind) {
        .block => |stmts| {
            try e.line("{{", .{});
            e.indent += 1;
            try e.pushScope();
            for (stmts) |st| try stmt(e, st);
            e.popScope();
            e.indent -= 1;
            try e.line("}}", .{});
        },
        .const_, .let_ => |d| try localDecl(e, s.line, s.kind == .const_, d),
        .fn_ => |f| try localFunction(e, f.name, f.body),
        .expr => |ex| {
            if (ex.kind == .assign) {
                const asg = ex.kind.assign;
                try e.line("{s} = {s};", .{ try expr(e, asg.target), try exprAs(e, asg.value, typeOf(e, asg.target)) });
                return;
            }
            if (try mutation(e, ex)) |text| {
                try e.line("{s};", .{text});
                return;
            }
            if (ex.kind == .call) {
                const c = ex.kind.call;
                if (c.callee.kind == .ident and e.isComponent(c.callee.kind.ident) and c.args.len == 0) {
                    try e.line("{s}(s, c);", .{c.callee.kind.ident});
                    return;
                }
            }
            if (ex.kind == .jsx) return jsx_emit.element(e, ex.kind.jsx, .{});
            // A call on its own: a callback the component was given, a
            // function the view declared, or one an import brought in.
            if (ex.kind == .call) {
                try e.line("{s};", .{try expr(e, ex)});
                return;
            }
            return e.x.fail(ex.line, "this statement has no rendering in a view", .{});
        },
        .if_ => |i| {
            try e.line("if {s} {{", .{try cond(e, i.cond)});
            e.indent += 1;
            try e.pushScope();
            try stmt(e, i.then);
            e.popScope();
            e.indent -= 1;
            if (i.els) |el| {
                try e.line("}} else {{", .{});
                e.indent += 1;
                try e.pushScope();
                try stmt(e, el);
                e.popScope();
                e.indent -= 1;
            }
            try e.line("}}", .{});
        },
        .switch_ => |sw| {
            try e.line("switch ({s}) {{", .{try expr(e, sw.expr)});
            e.indent += 1;
            // A union's cases are its values written as strings: `.open`.
            const union_values = if (typeOf(e, sw.expr)) |t| (if (t == .name) e.types.unionValues(t.name) else null) else null;
            var has_else = false;
            for (sw.cases) |case| {
                if (case.value) |v| {
                    const head = if (union_values) |values| blk: {
                        if (v.kind != .string) return e.x.fail(v.line, "a case of a union's switch is one of its values, written as a string", .{});
                        break :blk try caseTag(e, values, v);
                    } else try expr(e, v);
                    try e.line("{s} => {{", .{head});
                } else {
                    try e.line("else => {{", .{});
                    has_else = true;
                }
                e.indent += 1;
                try e.pushScope();
                try stmt(e, case.body);
                e.popScope();
                e.indent -= 1;
                try e.line("}},", .{});
            }
            if (!has_else) {
                try e.line("else => {{}},", .{});
            }
            e.indent -= 1;
            try e.line("}}", .{});
            return;
        },
        .while_ => |w| {
            try e.line("while ({s}) {{", .{try cond(e, w.cond)});
            e.indent += 1;
            try stmt(e, w.body);
            e.indent -= 1;
            try e.line("}}", .{});
        },
        .for_of => |f| {
            const iter = try expr(e, f.iter);
            const item_ty = if (typeOf(e, f.iter)) |t| t.elem() else null;
            if (f.index) |idx| {
                try e.line("for ({s}, 0..) |{s}, {s}| {{", .{ iter, f.item, idx });
            } else try e.line("for ({s}) |{s}| {{", .{ iter, f.item });
            e.indent += 1;
            try e.pushScope();
            try e.declare(f.item, f.item, item_ty);
            if (f.index) |idx| try e.declare(idx, idx, .number);
            try stmt(e, f.body);
            e.popScope();
            e.indent -= 1;
            try e.line("}}", .{});
        },
        .return_ => |v| {
            if (v) |ex| {
                if (try mutation(e, ex)) |text| return e.line("{s};", .{text});
                if (jsx_emit.containsJsx(ex)) return jsx_emit.value(e, ex, .{});
                try e.line("return {s};", .{try expr(e, ex)});
            } else try e.line("return;", .{});
        },
        .empty => {},
    }
}

/// A signal's new value written in Zig: the field, its setter, or a
/// `TextBuffer`'s `set`.
pub fn signalWrite(a: std.mem.Allocator, s: *const Signal, value: []const u8) diag.Error![]const u8 {
    if (s.text_buffer) return std.fmt.allocPrint(a, "s.{s}.set({s})", .{ s.name, value });
    if (s.owned) return std.fmt.allocPrint(a, "s.{s}({s})", .{ s.setter, value });
    return std.fmt.allocPrint(a, "s.{s} = {s}", .{ s.name, value });
}

fn useStateCall(v: *ast.Expr) ?*const @FieldType(ast.Expr.Kind, "call") {
    if (v.kind != .call) return null;
    const c = &v.kind.call;
    if (c.callee.kind != .ident or !eq(c.callee.kind.ident, "useState")) return null;
    return c;
}

fn localDecl(e: *Emit, line: u32, is_const: bool, d: ast.Decl) diag.Error!void {
    const value = d.value orelse return e.x.fail(line, "'{s}' needs a value", .{d.name});
    if (signalCall(value) != null) return;
    if (useStateCall(value)) |call| {
        if (e.isSignal(d.name)) return e.x.fail(line, "'{s}' is already a signal", .{d.name});
        if (call.args.len != 1) return e.x.fail(line, "useState takes one first value", .{});
        const init = call.args[0];
        const ty: ast.Type = if (call.type_args.len == 1) call.type_args[0] else switch (init.kind) {
            .number, .decimal => .number,
            .string => .string,
            .boolean => .boolean,
            else => return e.x.fail(line, "useState's first value is a literal", .{}),
        };
        var zig_type = try e.types.zig(ty, line);
        if (signals_mod.numberLiteral(init)) |n| {
            if (n.decimal and call.type_args.len == 0) zig_type = "f32";
        }
        try e.line("const {s} = c.state({s}, \"{s}\");", .{ d.name, zig_type, d.name });
        try e.local_state.put(e.x.a, d.name, .{ .ty = ty, .zig_type = zig_type });
        try e.declare(d.name, d.name, ty);
        return;
    }
    if (e.isSignal(d.name)) return e.x.fail(line, "'{s}' is already a signal", .{d.name});
    // A local's type, when it is known: a number needs one to be written to.
    const zig_ty = if (d.ty) |t| try e.types.zig(t, line) else blk: {
        const vt = typeOf(e, value) orelse break :blk null;
        break :blk switch (vt) {
            .number => if (value.kind == .decimal) "f32" else "i32",
            .boolean => "bool",
            .string => "[]const u8",
            else => null,
        };
    };
    const text = try exprAs(e, value, d.ty);
    if (zig_ty) |zt| {
        try e.line("{s} {s}: {s} = {s};", .{ if (is_const) "const" else "var", d.name, zt, text });
    } else try e.line("{s} {s} = {s};", .{ if (is_const) "const" else "var", d.name, text });
    try e.declare(d.name, d.name, d.ty orelse typeOf(e, value));
}

/// A signal's value as Zig reads it: the field, or a buffer's text.
pub fn signalRead(a: std.mem.Allocator, s: *const Signal) diag.Error![]const u8 {
    if (s.text_buffer) return std.fmt.allocPrint(a, "s.{s}.text()", .{s.name});
    return std.fmt.allocPrint(a, "s.{s}", .{s.name});
}

/// A signal written: `count.set(x)` and `count.update(n => x)`.
fn mutation(e: *Emit, ex: *ast.Expr) diag.Error!?[]const u8 {
    if (ex.kind != .call) return null;
    const call = ex.kind.call;
    if (call.callee.kind != .member) return null;
    const m = call.callee.kind.member;
    if (m.obj.kind != .ident) return null;
    if (e.local_state.get(m.obj.kind.ident)) |ls| {
        if (eq(m.name, "set")) {
            if (call.args.len != 1) return e.x.fail(ex.line, "'{s}.set' takes one value", .{m.obj.kind.ident});
            const v = try exprAs(e, call.args[0], ls.ty);
            return try std.fmt.allocPrint(e.x.a, "{s}.* = {s}", .{ m.obj.kind.ident, v });
        }
        if (eq(m.name, "update")) {
            if (call.args.len != 1 or call.args[0].kind != .arrow) return e.x.fail(ex.line, "'{s}.update' takes a function", .{m.obj.kind.ident});
            const ar = call.args[0].kind.arrow;
            if (ar.params.len != 1) return e.x.fail(ex.line, "'{s}.update' takes a function of one value", .{m.obj.kind.ident});
            try e.pushScope();
            defer e.popScope();
            try e.declare(ar.params[0], try std.fmt.allocPrint(e.x.a, "{s}.*", .{m.obj.kind.ident}), ls.ty);
            const ret = switch (ar.body.kind) {
                .return_ => |v| v orelse return e.x.fail(ex.line, "'{s}.update' returns its new value", .{m.obj.kind.ident}),
                else => return e.x.fail(ex.line, "'{s}.update' returns its new value", .{m.obj.kind.ident}),
            };
            const v = try exprAs(e, ret, ls.ty);
            return try std.fmt.allocPrint(e.x.a, "{s}.* = {s}", .{ m.obj.kind.ident, v });
        }
        return e.x.fail(ex.line, "'{s}.{s}' has no rendering: local state uses set() or update()", .{ m.obj.kind.ident, m.name });
    }
    const sig = e.signal(m.obj.kind.ident) orelse return null;
    if (eq(m.name, "set")) {
        if (call.args.len != 1) return e.x.fail(ex.line, "'{s}.set' takes one value", .{sig.name});
        const v = try exprAs(e, call.args[0], sig.ty);
        if (sig.text_buffer or sig.owned) {
            const written: []const u8 = if (sig.text_buffer)
                try std.fmt.allocPrint(e.x.a, "s.{s}.set({s})", .{ sig.name, v })
            else
                try std.fmt.allocPrint(e.x.a, "s.{s}({s})", .{ sig.setter, v });
            return written;
        }
        const text: []const u8 = try std.fmt.allocPrint(e.x.a, "s.{s} = {s}", .{ sig.name, v });
        return text;
    }
    if (!eq(m.name, "update")) return e.x.fail(ex.line, "'{s}.{s}' has no rendering: a signal is set with set() or update()", .{ sig.name, m.name });
    if (call.args.len != 1 or call.args[0].kind != .arrow) return e.x.fail(ex.line, "'{s}.update' takes a function", .{sig.name});
    const ar = call.args[0].kind.arrow;
    if (ar.params.len != 1) return e.x.fail(ex.line, "'{s}.update' takes a function of one value", .{sig.name});
    try e.pushScope();
    defer e.popScope();
    try e.declare(ar.params[0], try signalRead(e.x.a, sig), sig.ty);
    const ret = switch (ar.body.kind) {
        .return_ => |v| v orelse return e.x.fail(ex.line, "'{s}.update' returns its new value in one expression", .{sig.name}),
        else => return e.x.fail(ex.line, "'{s}.update' returns its new value in one expression", .{sig.name}),
    };
    const v = try exprAs(e, ret, sig.ty);
    if (sig.text_buffer or sig.owned) {
        const written: []const u8 = if (sig.text_buffer)
            try std.fmt.allocPrint(e.x.a, "s.{s}.set({s})", .{ sig.name, v })
        else
            try std.fmt.allocPrint(e.x.a, "s.{s}({s})", .{ sig.setter, v });
        return written;
    }
    const text: []const u8 = try std.fmt.allocPrint(e.x.a, "s.{s} = {s}", .{ sig.name, v });
    return text;
}
