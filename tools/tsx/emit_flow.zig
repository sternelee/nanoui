//! `<If>` and `<Each>`: the two control-flow elements. Both are sugar — a
//! `{cond && …}` and a `.map` do the same — and they exist because a screen
//! written by hand reads better with the choice and the loop named.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const controls = @import("emit_controls.zig");
const emit_jsx_mod = @import("emit_jsx.zig");

const if_props = [_][]const u8{"when"};
const each_props = [_][]const u8{ "of", "as" };

/// `<If when={busy()}>…</If>`: its children while the condition holds.
pub fn if_(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &if_props, "when", "it is not a box: put the class on what it wraps");
    const when = j.prop("when") orelse
        return e.x.fail(j.line, "an <If> needs when={{cond}}: the condition it draws on", .{});
    const ty = emit.typeOf(e, when) orelse
        return e.x.fail(when.line, "an <If>'s when is a condition: when={{done()}}", .{});
    if (ty != .boolean) return e.x.fail(when.line, "an <If>'s when holds a {s}, not a bool", .{controls.typeName(ty)});
    try e.line("if ({s}) {{", .{try emit.cond(e, when)});
    e.indent += 1;
    try e.pushScope();
    try emit_jsx_mod.children(e, j.children, .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// `<Each of={tasks()} as="t">…</Each>`: its children once per item, the item
/// bound to the name it is given (or `item`).
pub fn each(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &each_props, "of and as", "it is not a box: put the class on what it wraps");
    const of = j.prop("of") orelse
        return e.x.fail(j.line, "an <Each> needs of={{list}}: the list it walks", .{});
    const ty = emit.typeOf(e, of) orelse
        return e.x.fail(of.line, "an <Each>'s of is a list: of={{tasks()}}", .{});
    if (ty != .array) return e.x.fail(of.line, "an <Each>'s of holds a {s}, not a list", .{controls.typeName(ty)});
    const name = if (j.prop("as")) |v| (try controls.stringProp(e, v, "as")) else "\"item\"";
    const bare = if (name.len >= 2 and name[0] == '"') name[1 .. name.len - 1] else name;
    try e.line("for ({s}) |{s}| {{", .{ try emit.expr(e, of), bare });
    e.indent += 1;
    try e.pushScope();
    try e.declare(bare, bare, ty.array.*);
    // A row that does not read the item it is given is a row all the same:
    // Zig calls an unread capture an error, so it is read once, here.
    try e.line("_ = {s};", .{bare});
    try emit_jsx_mod.children(e, j.children, .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}
