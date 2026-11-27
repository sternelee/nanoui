//! Lists and records as Zig writes them. A list literal is built in the
//! frame's memory (or the state's, in `init`; or written as it is when it is
//! literal), a record literal is a struct initialization, `{ ...r, done: true }`
//! copies then assigns, and `.map`/`.filter` are `for` loops.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const style = @import("style.zig");
const emit_mod = @import("emit.zig");
const jsx_emit = @import("emit_jsx.zig");

const Emit = emit_mod.Emit;
const eq = emit_mod.eq;

/// `[a, ...b, c]` where the context says the list's type.
pub fn arrayLiteral(e: *Emit, items: []ast.ArrayItem, list_ty: ast.Type) diag.Error![]const u8 {
    const a = e.x.a;
    const el = list_ty.elem() orelse return e.x.fail(0, "not a list", .{});
    if (e.static_ctx) {
        var out: std.ArrayList(u8) = .empty;
        try out.appendSlice(a, "&.{ ");
        for (items, 0..) |item, i| {
            const v = switch (item) {
                .spread => return e.x.fail(0, "a signal's first value is literal: no spread in it", .{}),
                .expr => |v| v,
            };
            if (i > 0) try out.appendSlice(a, ", ");
            try out.appendSlice(a, try emit_mod.exprAs(e, v, el));
        }
        try out.appendSlice(a, " }");
        return out.items;
    }
    if (items.len == 0) return "&.{}";
    const el_zig = try e.types.zig(el, 0);
    const label = try e.enterBlock();
    defer e.leaveBlock();
    var out: std.ArrayList(u8) = .empty;
    const acc = try std.fmt.allocPrint(a, "{s}_l", .{label});
    try out.print(a, "({s}: {{{s}var {s}: std.ArrayList({s}) = .empty;", .{ label, try e.nl(0), acc, el_zig });
    for (items) |item| switch (item) {
        .spread => |v| {
            if (emit_mod.typeOf(e, v)) |vt| {
                if (!vt.eql(list_ty)) return e.x.fail(v.line, "a spread here needs a list of the same type", .{});
            }
            try out.print(a, "{s}{s}.appendSlice({s}, {s}) catch {{}};", .{ try e.nl(0), acc, e.alloc, try emit_mod.exprAs(e, v, list_ty) });
        },
        .expr => |v| try out.print(a, "{s}{s}.append({s}, {s}) catch {{}};", .{ try e.nl(0), acc, e.alloc, try emit_mod.exprAs(e, v, el) }),
    };
    try out.print(a, "{s}break :{s} {s}.items;{s}}})", .{ try e.nl(0), label, acc, try e.nl(-1) });
    return out.items;
}

/// `{ id: 1, title: "x" }` as `Task{ … }`, or `{ ...t, done: true }` as a copy.
pub fn objectLiteral(e: *Emit, ex: *ast.Expr, ty: ast.Type) diag.Error![]const u8 {
    const a = e.x.a;
    const o = ex.kind.object;
    if (ty != .name) return e.x.fail(ex.line, "a record literal needs a record type: an interface's name", .{});
    const name = ty.name;
    const iface = e.types.find(name) orelse return e.x.fail(ex.line, "no interface named '{s}'", .{name});
    if (o.spread) |src| {
        if (emit_mod.typeOf(e, src)) |st| {
            if (!st.eql(ty)) return e.x.fail(ex.line, "a spread here needs a record of the same type, '{s}'", .{name});
        }
        const label = try e.enterBlock();
        defer e.leaveBlock();
        var out: std.ArrayList(u8) = .empty;
        try out.print(a, "({s}: {{{s}var v = {s};", .{ label, try e.nl(0), try emit_mod.expr(e, src) });
        for (o.fields) |f| {
            const fty = e.types.field(name, f.name) orelse return e.x.fail(f.line, "'{s}' has no field '{s}'", .{ name, f.name });
            try out.print(a, "{s}v.{s} = {s};", .{ try e.nl(0), f.name, try emit_mod.exprAs(e, f.value, fty) });
        }
        try out.print(a, "{s}break :{s} v;{s}}})", .{ try e.nl(0), label, try e.nl(-1) });
        return out.items;
    }
    for (iface.fields) |f| {
        var found = false;
        for (o.fields) |g| if (eq(f.name, g.name)) {
            found = true;
        };
        if (!found and !f.optional) return e.x.fail(ex.line, "'{s}' has no '{s}': a record literal gives every non-optional field", .{ name, f.name });
    }
    var out: std.ArrayList(u8) = .empty;
    try out.print(a, "{s}{{ ", .{name});
    for (o.fields, 0..) |f, i| {
        const fty = e.types.field(name, f.name) orelse return e.x.fail(f.line, "'{s}' has no field '{s}'", .{ name, f.name });
        if (i > 0) try out.appendSlice(a, ", ");
        try out.print(a, ".{s} = {s}", .{ f.name, try emit_mod.exprAs(e, f.value, fty) });
    }
    try out.appendSlice(a, " }");
    return out.items;
}

/// `list.map((x) => …)` or `list.filter((x) => …)` as a value, built in the
/// frame's memory.
pub fn listCall(e: *Emit, ex: *ast.Expr, el: ast.Type) diag.Error![]const u8 {
    const a = e.x.a;
    const c = ex.kind.call;
    const m = c.callee.kind.member;
    const ar = try arrowOf(e, ex, c);
    const ret = try returns(e, ex, ar, m.name);
    const el_zig = try e.types.zig(el, 0);
    const label = try e.enterBlock();
    defer e.leaveBlock();
    var out: std.ArrayList(u8) = .empty;
    const acc = try std.fmt.allocPrint(a, "{s}_l", .{label});
    try out.print(a, "({s}: {{{s}var {s}: std.ArrayList({s}) = .empty;", .{ label, try e.nl(0), acc, el_zig });
    try out.appendSlice(a, try e.nl(0));
    try e.pushScope();
    try loopHeader(e, &out, try emit_mod.expr(e, m.obj), ar, el);
    // The loop's body is a line further in, and what it holds nests from there.
    _ = try e.enterBlock();
    if (eq(m.name, "filter")) {
        try out.print(a, "{s}if {s} {s}.append({s}, {s}) catch {{}};", .{ try e.nl(0), try emit_mod.cond(e, ret), acc, e.alloc, ar.params[0] });
    } else try out.print(a, "{s}{s}.append({s}, {s}) catch {{}};", .{ try e.nl(0), acc, e.alloc, try emit_mod.exprAs(e, ret, el) });
    e.leaveBlock();
    e.popScope();
    try out.print(a, "{s}}}{s}break :{s} {s}.items;{s}}})", .{ try e.nl(0), try e.nl(0), label, acc, try e.nl(-1) });
    return out.items;
}

/// `list.map((x, i) => <Row key={x.id}>…</Row>)` as a `for` over the list.
pub fn mapJsx(e: *Emit, ex: *ast.Expr, inherited: style.TextBits) diag.Error!void {
    const c = ex.kind.call;
    const m = c.callee.kind.member;
    const ar = try arrowOf(e, ex, c);
    const ret = try returns(e, ex, ar, m.name);
    const el = if (emit_mod.typeOf(e, m.obj)) |t| t.elem() else null;
    try e.pushScope();
    var header: std.ArrayList(u8) = .empty;
    try loopHeader(e, &header, try emit_mod.expr(e, m.obj), ar, el);
    try e.line("{s}", .{header.items});
    e.indent += 1;
    try jsx_emit.value(e, ret, inherited);
    e.indent -= 1;
    e.popScope();
    try e.line("}}", .{});
}

fn arrowOf(e: *Emit, ex: *ast.Expr, c: anytype) diag.Error!ast.Arrow {
    if (c.args.len != 1 or c.args[0].kind != .arrow) return e.x.fail(ex.line, "{s} takes one function", .{c.callee.kind.member.name});
    const ar = c.args[0].kind.arrow;
    if (ar.params.len == 0 or ar.params.len > 2) return e.x.fail(ex.line, "{s}'s function takes the item, and its index if it wants it", .{c.callee.kind.member.name});
    return ar;
}

fn returns(e: *Emit, ex: *ast.Expr, ar: ast.Arrow, name: []const u8) diag.Error!*ast.Expr {
    return switch (ar.body.kind) {
        .return_ => |v| v orelse e.x.fail(ex.line, "{s}'s function returns a value", .{name}),
        else => e.x.fail(ex.line, "{s}'s function returns one expression", .{name}),
    };
}

/// `for (list) |x| {` or `for (list, 0..) |x, i| {`, with `x` and `i` bound.
fn loopHeader(e: *Emit, out: *std.ArrayList(u8), list: []const u8, ar: ast.Arrow, el: ?ast.Type) diag.Error!void {
    const a = e.x.a;
    if (ar.params.len == 2) {
        try out.print(a, "for ({s}, 0..) |{s}, {s}| {{", .{ list, ar.params[0], ar.params[1] });
    } else try out.print(a, "for ({s}) |{s}| {{", .{ list, ar.params[0] });
    try e.declare(ar.params[0], ar.params[0], el);
    if (ar.params.len == 2) try e.declare(ar.params[1], ar.params[1], .number);
}
