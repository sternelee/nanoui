//! Toasts: `<Toaster corner="bottom-right" width={340} glass />`, the app's
//! stack of them drawn once near the end of the view, and `toast(…)`, a push
//! onto it from anywhere a view runs — a handler, a helper, a callback.
//!
//! The stack lives in the state (`s.toasts`, a `kit.toast.Toaster`), so the
//! file reads first whether it is used at all: `State` is written before the
//! view, and a file without a toast must keep the state it had.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const controls = @import("emit_controls.zig");
const emit_jsx_mod = @import("emit_jsx.zig");

const toaster_props = [_][]const u8{ "corner", "width", "glass" };

/// Where the stack sits, as the `kit.toast.Corner` each name is.
const corners = [_][]const u8{ "top-right", "bottom-right", "bottom-left", "top-left" };

/// The five names a toast's status may be, after `kit.Status`.
const statuses = [_][]const u8{ "neutral", "info", "success", "warning", "danger" };

/// Whether the file uses the toaster at all — a `<Toaster>` anywhere in it, or
/// a `toast(…)` — so that `State` has the field the two write to. Read before
/// anything is emitted; a refusal is left to where the view is written.
pub fn scan(e: *emit.Emit, prog: *ast.Program) diag.Error!void {
    for (prog.components) |c| try walkStmt(e, c.body);
    // The field is a `kit` type, so the preamble names the kit.
    if (e.toasts) e.uses_kit = true;
    for (prog.components) |c| try walkStmt(e, c.body);
}

fn walkStmt(e: *emit.Emit, s: *ast.Stmt) diag.Error!void {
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

fn walkExpr(e: *emit.Emit, ex: *ast.Expr) diag.Error!void {
    switch (ex.kind) {
        .jsx => |j| {
            if (emit.eq(j.name, "Toaster")) e.toasts = true;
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
            if (c.callee.kind == .ident and emit.eq(c.callee.kind.ident, "toast")) e.toasts = true;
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

/// `<Toaster corner="bottom-right" width={340} glass />`: what the stack it
/// draws is, then the drawing itself — last in the frame, by its nature.
pub fn toaster(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &toaster_props, "corner, width and glass", "say width={340} instead", "a <{s}> is empty: it draws the toast stack");
    e.toasts = true;
    e.uses_kit = true;
    if (j.prop("corner")) |v| {
        const at = try controls.nameOf(e, v, "corner", &corners, "top-right, bottom-right, bottom-left or top-left");
        try e.line("s.toasts.corner = .{s};", .{try tag(e.x.a, at)});
    }
    if (try controls.numberProp(e, j, "width", "340")) |w| try e.line("s.toasts.width = {s};", .{w});
    if (j.has("glass")) {
        if (j.prop("glass")) |v| {
            if (emit.typeOf(e, v)) |ty| if (ty != .boolean) return e.x.fail(v.line, "glass is on or off: glass alone, or glass={{on}}", .{});
            try e.line("s.toasts.glass = {s};", .{try emit.expr(e, v)});
        } else try e.line("s.toasts.glass = true;", .{});
    }
    try e.line("s.toasts.view(c);", .{});
}

/// `toast("Saved")`, `toast("Added", "Buy milk")`, `toast("Added", "Buy milk",
/// "success")`: a push onto the state's stack, which a `<Toaster>` draws. A
/// file with no `<Toaster>` still takes the push: the stack is never drawn.
pub fn push(e: *emit.Emit, ex: *ast.Expr) diag.Error![]const u8 {
    const c = ex.kind.call;
    if (c.args.len == 0) return e.x.fail(ex.line, "toast(…) needs a title: toast(\"Saved\")", .{});
    if (c.args.len > 3) return e.x.fail(ex.line, "toast(…) takes a title, a message and a status: toast(\"Added\", \"Buy milk\", \"success\")", .{});
    e.toasts = true;
    e.uses_kit = true;
    var fields: std.ArrayList([]const u8) = .empty;
    const title = try words(e, c.args[0], "a toast's title is a string: toast(\"Saved\")");
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".title = {s}", .{title}));
    if (c.args.len > 1) {
        const message = try words(e, c.args[1], "a toast's message is a string: toast(\"Added\", \"Buy milk\")");
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".message = {s}", .{message}));
    }
    if (c.args.len > 2) {
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".status = .{s}", .{try statusOf(e, c.args[2])}));
    }
    return std.fmt.allocPrint(e.x.a, "s.toasts.push({s})", .{try emit_jsx_mod.structLiteral(e.x.a, fields.items)});
}

/// A toast's words: a string literal, or a string the frame holds.
fn words(e: *emit.Emit, v: *ast.Expr, said: []const u8) diag.Error![]const u8 {
    if (v.kind == .string) return emit.expr(e, v);
    if (emit.typeOf(e, v)) |ty| if (ty == .string) return emit.expr(e, v);
    return e.x.fail(v.line, "{s}", .{said});
}

/// A toast's status: one of five names, written as a string.
fn statusOf(e: *emit.Emit, v: *ast.Expr) diag.Error![]const u8 {
    const name = switch (v.kind) {
        .string => |s| s,
        else => return e.x.fail(v.line, "a toast's status is one of five names, written as a string: toast(\"Added\", \"Buy milk\", \"success\")", .{}),
    };
    for (statuses) |known| if (emit.eq(name, known)) return known;
    return e.x.fail(v.line, "'{s}' is not a status: neutral, info, success, warning or danger", .{name});
}

/// `bottom-right` as the enum tag it is: `bottom_right`.
fn tag(a: std.mem.Allocator, name: []const u8) diag.Error![]const u8 {
    const out = try a.alloc(u8, name.len);
    for (name, out) |ch, *o| o.* = if (ch == '-') '_' else ch;
    return out;
}
