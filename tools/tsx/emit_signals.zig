//! The signals of a view: which `const`s are signals, what each holds, and
//! which strings a `TextField` edits. Collected before anything is written,
//! since `State` is written first.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const types_mod = @import("types.zig");
const emit_mod = @import("emit.zig");

const Emit = emit_mod.Emit;
const eq = emit_mod.eq;
const exprAs = emit_mod.exprAs;

// Signals.

/// The string signals a box edits: `<TextField value={name()} />` makes
/// `name` the field's buffer, and so does the search box a `<Command>` draws.
/// makes `name` the field's buffer.
pub fn findTextFields(e: *Emit, s: *ast.Stmt) diag.Error!void {
    try walkStmt(e, s);
}

fn walkStmt(e: *Emit, s: *ast.Stmt) diag.Error!void {
    switch (s.kind) {
        .block => |stmts| for (stmts) |st| try walkStmt(e, st),
        .const_, .let_ => |d| if (d.value) |v| try walkExpr(e, v),
        .expr => |ex| try walkExpr(e, ex),
        .if_ => |i| {
            try walkExpr(e, i.cond);
            try walkStmt(e, i.then);
            if (i.els) |el| try walkStmt(e, el);
        },
        .for_of => |f| {
            try walkExpr(e, f.iter);
            try walkStmt(e, f.body);
        },
        .while_ => |w| {
            try walkExpr(e, w.cond);
            try walkStmt(e, w.body);
        },
        .switch_ => |sw| {
            try walkExpr(e, sw.expr);
            for (sw.cases) |case| try walkStmt(e, case.body);
        },
        .return_ => |v| if (v) |ex| try walkExpr(e, ex),
        .fn_ => |f| try walkStmt(e, f.body),
        .empty => {},
    }
}

fn walkExpr(e: *Emit, ex: *ast.Expr) diag.Error!void {
    switch (ex.kind) {
        .jsx => |j| {
            // A dock keeps its panels in the state, so the state has to know
            // before it is written that one is drawn.
            if (eq(j.name, "DockArea")) e.dock_used = true;
            if (eq(j.name, "TextField") or eq(j.name, "Command") or eq(j.name, "Combobox")) {
                if (j.prop("value")) |v| {
                    if (v.kind == .call and v.kind.call.callee.kind == .ident and v.kind.call.args.len == 0) {
                        try e.text_bound.put(e.x.a, v.kind.call.callee.kind.ident, {});
                    } else return e.x.fail(j.line, "a {s}'s value is the signal it edits: value={{name()}}", .{j.name});
                }
            }
            for (j.props) |p| if (p.value) |v| try walkExpr(e, v);
            for (j.children) |child| switch (child) {
                .expr => |v| try walkExpr(e, v),
                .element => |el| {
                    var inner = ast.Expr{ .kind = .{ .jsx = el }, .line = el.line };
                    try walkExpr(e, &inner);
                },
                .text => {},
            };
        },
        .template => |parts| for (parts) |p| switch (p) {
            .expr => |v| try walkExpr(e, v),
            .text => {},
        },
        .member => |m| try walkExpr(e, m.obj),
        .index => |i| {
            try walkExpr(e, i.obj);
            try walkExpr(e, i.idx);
        },
        .call => |c| {
            try walkExpr(e, c.callee);
            for (c.args) |a| try walkExpr(e, a);
        },
        .unary => |u| try walkExpr(e, u.val),
        .binary => |b| {
            try walkExpr(e, b.l);
            try walkExpr(e, b.r);
        },
        .ternary => |t| {
            try walkExpr(e, t.cond);
            try walkExpr(e, t.t);
            try walkExpr(e, t.f);
        },
        .assign => |asg| {
            try walkExpr(e, asg.target);
            try walkExpr(e, asg.value);
        },
        .arrow => |ar| try walkStmt(e, ar.body),
        .array => |items| for (items) |item| switch (item) {
            .expr => |v| try walkExpr(e, v),
            .spread => |v| try walkExpr(e, v),
        },
        .object => |o| {
            for (o.fields) |f| try walkExpr(e, f.value);
            if (o.spread) |sp| try walkExpr(e, sp);
        },
        .number, .decimal, .string, .boolean, .ident, .null => {},
    }
}

pub fn collectSignals(e: *Emit, s: *ast.Stmt) diag.Error!void {
    switch (s.kind) {
        .block => |stmts| for (stmts) |st| try collectSignals(e, st),
        .const_ => |d| {
            const v = d.value orelse return;
            if (signalCall(v)) |call| try addSignal(e, s.line, d.name, call);
        },
        .if_ => |i| {
            try collectSignals(e, i.then);
            if (i.els) |el| try collectSignals(e, el);
        },
        .for_of => |f| try collectSignals(e, f.body),
        .while_ => |w| try collectSignals(e, w.body),
        .switch_ => |sw| for (sw.cases) |case| try collectSignals(e, case.body),
        .fn_ => |f| try collectSignals(e, f.body),
        else => {},
    }
}

/// The call when the expression is `signal(…)` or `signal<T>(…)`.
pub fn signalCall(v: *ast.Expr) ?*const @FieldType(ast.Expr.Kind, "call") {
    if (v.kind != .call) return null;
    const c = &v.kind.call;
    if (c.callee.kind != .ident or !eq(c.callee.kind.ident, "signal")) return null;
    return c;
}

fn addSignal(e: *Emit, line: u32, name: []const u8, call: *const @FieldType(ast.Expr.Kind, "call")) diag.Error!void {
    if (e.isSignal(name)) return e.x.fail(line, "two signals named '{s}'", .{name});
    if (call.args.len != 1) return e.x.fail(line, "signal takes one first value", .{});
    if (call.type_args.len > 1) return e.x.fail(line, "signal names one type: signal<Task[]>([])", .{});
    const init = call.args[0];
    const ty: ast.Type = if (call.type_args.len == 1) call.type_args[0] else switch (init.kind) {
        .number, .decimal => .number,
        .string => .string,
        .boolean => .boolean,
        .array => return e.x.fail(line, "a list signal names its type: signal<Task[]>([])", .{}),
        .object => return e.x.fail(line, "a record signal names its type: signal<Task>({{ … }})", .{}),
        else => return e.x.fail(line, "a signal's first value is literal", .{}),
    };
    var owned = try e.types.owns(ty, line);
    var zig_type = try e.types.zig(ty, line);
    if (numberLiteral(init)) |n| {
        if (n.decimal and call.type_args.len == 0) zig_type = "f32";
    }
    if (!isLiteral(init)) return e.x.fail(line, "a signal's first value is literal: numbers, strings, booleans, records and lists of them", .{});

    // A string a TextField edits is the field's own buffer.
    const text_buffer = ty == .string and e.text_bound.contains(name);
    if (text_buffer) {
        if (call.type_args.len == 1 and call.type_args[0] != .string) return e.x.fail(line, "'{s}' is bound to a TextField: its signal holds a string", .{name});
        owned = false;
        zig_type = "ui.TextBuffer";
    }

    if (text_buffer) {
        try e.signals.append(e.x.a, .{ .name = name, .ty = ty, .zig_type = zig_type, .first = init, .owned = false, .text_buffer = true });
    } else if (owned) {
        const setter = try std.fmt.allocPrint(e.x.a, "set{s}", .{try types_mod.pascal(e.x.a, name)});
        try e.signals.append(e.x.a, .{ .name = name, .ty = ty, .zig_type = zig_type, .first = init, .owned = true, .setter = setter });
    } else {
        e.static_ctx = true;
        const text = try exprAs(e, init, ty);
        e.static_ctx = false;
        try e.signals.append(e.x.a, .{ .name = name, .ty = ty, .zig_type = zig_type, .init = text, .owned = false });
    }
}

/// A number literal, or a negated one: `0`, `-1`, `0.5`.
pub fn numberLiteral(ex: *ast.Expr) ?struct { value: f64, decimal: bool } {
    return switch (ex.kind) {
        .number => |n| .{ .value = n, .decimal = false },
        .decimal => |d| .{ .value = d, .decimal = true },
        .unary => |u| if (u.op == .neg) numberLiteral(u.val) else null,
        else => null,
    };
}

/// Whether an expression is written as it is: a value `init` can hold
/// without a frame to build it in.
pub fn isLiteral(ex: *ast.Expr) bool {
    return switch (ex.kind) {
        .number, .decimal, .string, .boolean, .null => true,
        .unary => |u| u.op == .neg and isLiteral(u.val),
        .array => |items| blk: {
            for (items) |item| switch (item) {
                .spread => break :blk false,
                .expr => |v| if (!isLiteral(v)) break :blk false,
            };
            break :blk true;
        },
        .object => |o| blk: {
            if (o.spread != null) break :blk false;
            for (o.fields) |f| if (!isLiteral(f.value)) break :blk false;
            break :blk true;
        },
        else => false,
    };
}
