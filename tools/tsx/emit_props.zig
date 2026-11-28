//! Components with props, and the callbacks they are given: each component's
//! `Props` struct and its call sites, a callback's function, and what the
//! callback captures from the place it was written (a context the call site
//! builds in the frame's memory).
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit_mod = @import("emit.zig");
const jsx_emit = @import("emit_jsx.zig");
const style = @import("style.zig");

const Emit = emit_mod.Emit;
const Binding = emit_mod.Binding;
const eq = emit_mod.eq;
const stmt = emit_mod.stmt;

const callback_ty = emit_mod.callback_ty;

/// A handler's signature: the context its call site gave it, the state of
/// the file it was written in (generic `S` in a unit another file calls),
/// and the view's context.
fn cbSig(e: *Emit) []const u8 {
    return if (e.generic) "ctx: ?*const anyopaque, s: *S, c: *ui.Context" else "ctx: ?*const anyopaque, s: *State, c: *ui.Context";
}

/// A callback's type as it is written at its use: `Callback`, or `Callback`
/// taking the state's type in a generic unit.
fn cbType(e: *Emit, t: ast.Type) diag.Error![]const u8 {
    const base = switch (t) {
        .callback, .children => callback_ty,
        .callback_of => try e.types.callbackName(e.x.a, t),
        else => return e.x.fail(0, "a callback's type", .{}),
    };
    return base;
}

pub fn writeCallbacks(e: *Emit) diag.Error!void {
    for (e.callbacks.items) |cb| {
        if (cb.captures.items.len > 0) {
            try e.line("const {s} = struct {{", .{cb.ctx_name});
            for (cb.captures.items, 0..) |b, i| try e.line("    f{d}: {s},", .{ i, try captureType(e, b) });
            try e.line("}};", .{});
        }
        if (cb.arg_ty) |ty| {
            try e.line("fn {s}({s}, arg: {s}) void {{", .{ cb.name, cbSig(e), try e.types.zig(ty, 0) });
        } else try e.line("fn {s}({s}) void {{", .{ cb.name, cbSig(e) });
        e.indent += 1;
        try e.pushScope();
        // The value the component calls it with, under the name the arrow
        // gave it (`(task) => …`).
        if (cb.arg_ty != null and cb.param_name.len > 0) try e.declare(cb.param_name, "arg", cb.arg_ty);
        // A body need not read all three: discarding them through their
        // address is never the "pointless discard" of the name itself.
        try e.line("_ = &ctx;", .{});
        try e.line("_ = &s;", .{});
        try e.line("_ = &c;", .{});
        // The call site's locals are not in scope here: a callback reads
        // the state, and the component passes it what it needs through props
        // — or, when it reads a local of the call site, through its context.
        if (cb.captures.items.len > 0) {
            try e.line("const cap: *const {s} = @ptrCast(@alignCast(ctx.?));", .{cb.ctx_name});
            for (cb.captures.items, 0..) |b, i| try e.declare(b.text, try std.fmt.allocPrint(e.x.a, "cap.f{d}", .{i}), b.ty);
        }
        if (cb.children) |chs| try jsx_emit.children(e, chs, cb.inherited);
        if (cb.handler) |h| try handlerBody(e, h);
        if (cb.body) |b| try stmt(e, b);
        e.popScope();
        e.indent -= 1;
        try e.line("}}", .{});
        try e.line("", .{});
    }
}

/// A capture's field type as Zig writes it, from the binding's type.
fn captureType(e: *Emit, b: Binding) diag.Error![]const u8 {
    const t = b.ty orelse return e.x.fail(0, "a callback captures a value of a known type", .{});
    return switch (t) {
        .number => "i32",
        .string => "[]const u8",
        .boolean => "bool",
        .callback, .callback_of, .children => try cbType(e, t),
        .array => |el| try std.fmt.allocPrint(e.x.a, "[]const {s}", .{try e.types.zig(el.*, 0)}),
        .name => try e.types.zig(t, 0),
    };
}

pub fn component(e: *Emit, c: ast.Component) diag.Error!void {
    const takes = c.props.len > 0;
    if (takes) {
        try e.line("pub fn {s}(s: *{s}, c: *ui.Context, p: {s}_Props) void {{", .{ c.name, e.st, c.name });
    } else try e.line("pub fn {s}(s: *{s}, c: *ui.Context) void {{", .{ c.name, e.st });
    e.indent += 1;
    try e.pushScope();
    try e.declare("c", "c", null);
    // A component that reads only its props uses neither: discarding them
    // through their address is never the "pointless discard" of the name.
    try e.line("_ = &s;", .{});
    try e.line("_ = &c;", .{});
    for (c.props) |p| try e.declare(p.name, try std.fmt.allocPrint(e.x.a, "p.{s}", .{p.name}), p.ty orelse .callback);
    // What the body may read is a prop here, and a `<DockArea>`'s content is
    // written outside it: the element asks, and refuses by name.
    const outer_props = e.component_props;
    e.component_props = c.props.len;
    switch (c.body.kind) {
        .block => |stmts| for (stmts) |st| try stmt(e, st),
        else => try stmt(e, c.body),
    }
    e.component_props = outer_props;
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    try e.line("", .{});
}

pub fn newChildrenCallback(e: *Emit, chs: []const ast.JsxChild, inherited: style.TextBits, caps: []const Binding) diag.Error![]const u8 {
    e.temp += 1;
    const fn_name = try std.fmt.allocPrint(e.x.a, "children{d}", .{e.temp});
    const ctx_name = if (caps.len > 0) try std.fmt.allocPrint(e.x.a, "{s}_Ctx", .{fn_name}) else "";
    var caps_list: std.ArrayList(Binding) = .empty;
    for (caps) |b| try caps_list.append(e.x.a, b);
    try e.callbacks.append(e.x.a, .{ .name = fn_name, .site = "children", .captures = caps_list, .ctx_name = ctx_name, .children = chs, .inherited = inherited });
    return fn_name;
}

/// `pub const TaskRow_Props = struct { task: Task, onToggle: ?*const fn (s: *State) void };`
pub fn propsStruct(e: *Emit, c: ast.Component) diag.Error!void {
    if (c.props.len == 0) return;
    // In a unit another file calls, the props hold callbacks of *its* state,
    // so the struct is a function of the state's type.
    try e.line("pub const {s}_Props = struct {{", .{c.name});
    const pad: []const u8 = "    ";
    for (c.props) |p| {
        const t = p.ty orelse .callback;
        const known = t == .callback or t == .callback_of or t == .children;
        // A prop's callback type is needed here even when this file creates
        // none of them: the caller passes one in.
        if (t == .callback_of) {
            var seen = false;
            for (e.callback_args.items) |x| if (x.eql(t.callback_of.*)) {
                seen = true;
            };
            if (!seen) try e.callback_args.append(e.x.a, t.callback_of.*);
        }
        const ty = if (known) try cbType(e, t) else try e.types.zig(t, p.line);
        if (known) {
            try e.line("{s}{s}: {s} = .{{}},", .{ pad, p.name, ty });
        } else try e.line("{s}{s}: {s},", .{ pad, p.name, ty });
    }
    try e.line("}};", .{});
    try e.line("", .{});
}

// Statements.

/// `function add() {…}`: written once as a function of the state (it is
/// called from several handlers, each of which is its own function), and
/// the name is bound to it.
pub fn localFunction(e: *Emit, name: []const u8, body: *ast.Stmt) diag.Error!void {
    if (e.isSignal(name)) return e.x.fail(0, "'{s}' is a signal and a function", .{name});
    e.temp += 1;
    const fn_name = try std.fmt.allocPrint(e.x.a, "{s}{d}", .{ name, e.temp });
    try e.callbacks.append(e.x.a, .{ .name = fn_name, .body = body, .site = name });
    try e.declare(name, fn_name, .callback);
}

/// What a callback reads from its call site: its body is written once in
/// a probing `Emit` of its own, where a name not in scope is looked up in
/// the call site's scopes and recorded. What the probe writes is thrown away.
pub fn capturesOf(parent: *Emit, body: *const ast.Stmt) diag.Error![]const Binding {
    return capturesOfWith(parent, body, null);
}

/// `capturesOf`, with the parameter the arrow takes already in scope: a
/// callback prop's value is the component's to give, not the call site's.
pub fn capturesOfWith(parent: *Emit, body: *const ast.Stmt, param: ?Binding) diag.Error![]const Binding {
    var probe: Emit = .{
        .x = parent.x,
        .source = parent.source,
        .types = parent.types,
        .components = parent.components,
        .props = parent.props,
        .signals = parent.signals,
        .probing = true,
        .caller_scopes = parent.scopes.items,
        .alloc = parent.alloc,
        .static_ctx = parent.static_ctx,
    };
    probe.mem = parent.mem;
    probe.mem.needed = .empty;
    const saved_msg = parent.x.msg;
    const saved_line = parent.x.line;
    probe.pushScope() catch |err| return err;
    if (param) |pb| try probe.declare(pb.text, pb.text, pb.ty);
    _ = stmt(&probe, @constCast(body)) catch |err| {
        const msg = parent.x.msg;
        const line = parent.x.line;
        parent.x.msg = saved_msg;
        parent.x.line = saved_line;
        if (err == error.OutOfMemory) return err;
        // The probe's own complaints are real errors: a name it cannot
        // capture is one the body cannot use either. Others (a name the
        // body gets wrong) are reported when it is written for real.
        if (std.mem.indexOf(u8, msg, "cannot capture") != null or std.mem.indexOf(u8, msg, "no type to capture") != null) {
            parent.x.msg = msg;
            parent.x.line = line;
            return err;
        }
    };
    return probe.probe_found.items;
}

/// `() => {…}`: an event handler.
/// A callback's function, registered to be written after the components,
/// with a context struct when it captures.
pub fn newCallback(e: *Emit, h: *ast.Expr, caps: []const Binding) diag.Error![]const u8 {
    return newCallbackWith(e, h, caps, null, "");
}

/// A callback the component calls with a value: `arg_ty` is that value's
/// type, `param` the name its arrow gives it.
pub fn newCallbackWith(e: *Emit, h: *ast.Expr, caps: []const Binding, arg_ty: ?ast.Type, param: []const u8) diag.Error![]const u8 {
    e.temp += 1;
    const fn_name = try std.fmt.allocPrint(e.x.a, "cb{d}", .{e.temp});
    var captures: std.ArrayList(Binding) = .empty;
    try captures.appendSlice(e.x.a, caps);
    const ctx_name = if (caps.len > 0) try std.fmt.allocPrint(e.x.a, "{s}_Ctx", .{fn_name}) else "";
    try e.callbacks.append(e.x.a, .{ .name = fn_name, .handler = h, .site = "", .captures = captures, .ctx_name = ctx_name, .arg_ty = arg_ty, .param_name = param });
    if (arg_ty) |ty| {
        var known = false;
        for (e.callback_args.items) |t| if (t.eql(ty)) {
            known = true;
        };
        if (!known) try e.callback_args.append(e.x.a, ty);
    }
    return fn_name;
}

pub fn newExpr(e: *Emit, kind: ast.Expr.Kind, line: u32) diag.Error!*ast.Expr {
    const ex = try e.x.a.create(ast.Expr);
    ex.* = .{ .kind = kind, .line = line };
    return ex;
}

pub fn handlerWith(e: *Emit, h: *ast.Expr, param: ?Binding) diag.Error!void {
    // `onPress={add}` or `onPress={onToggle}`: a function the view declared,
    // or a callback prop, which is called with the state.
    if (param == null) switch (h.kind) {
        .ident => |name| {
            if (e.lookup(name)) |b| {
                // A callback prop is a `Callback` (called through its own
                // `call`); a function the view declared is a plain function.
                if (b.ty != null and b.ty.? == .callback_of) return e.x.fail(h.line, "'{s}' is a callback of one value: call it with that value", .{name});
                if (b.ty != null and b.ty.? == .callback) {
                    if (std.mem.startsWith(u8, b.text, "p.")) return e.line("{s}.call(s, c);", .{b.text});
                    return e.line("{s}(null, s, c);", .{b.text});
                }
            }
        },
        else => {},
    };
    switch (h.kind) {
        .arrow => |ar| {
            if (ar.params.len != @intFromBool(param != null)) {
                if (param != null) return e.x.fail(h.line, "this handler takes the widget's new value, or nothing", .{});
                return e.x.fail(h.line, "an event handler here takes no arguments", .{});
            }
            try e.pushScope();
            if (param) |b| try e.declare(ar.params[0], b.text, b.ty);
            try stmt(e, ar.body);
            e.popScope();
        },
        else => return e.x.fail(h.line, "an event handler is a function: onPress={{() => …}}", .{}),
    }
}

/// A callback prop's body: an arrow of no arguments, in a scope of its own.
pub fn handlerBody(e: *Emit, h: *ast.Expr) diag.Error!void {
    switch (h.kind) {
        .arrow => |ar| {
            // A callback the component calls with a value has that value in
            // scope already (`arg`, under the name the arrow gave it).
            const given = ar.params.len == 1 and e.lookup(ar.params[0]) != null;
            if (ar.params.len != 0 and !given) return e.x.fail(h.line, "a component's callback takes no arguments", .{});
            try e.pushScope();
            try stmt(e, ar.body);
            e.popScope();
        },
        else => return e.x.fail(h.line, "a component's callback is a function: onToggle={{() => …}}", .{}),
    }
}

pub fn handler(e: *Emit, h: *ast.Expr) diag.Error!void {
    try handlerWith(e, h, null);
}
