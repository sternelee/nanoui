//! Over the page: `Dialog`, a panel in the middle with a title, a
//! description, what the app puts in it, and OK and Cancel, and `Sheet`, a
//! panel slid in from an edge. Both are `kit` widgets drawn while the signal
//! they are bound to is true, and both close by setting it false themselves —
//! Escape, the ✕, Cancel, the dimming behind them, or OK. What a dialog's
//! buttons did this frame is the `Result` its `end` returns.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const controls = @import("emit_controls.zig");
const emit_jsx_mod = @import("emit_jsx.zig");

const dialog_props = [_][]const u8{
    "open",      "title",           "description", "width", "ok",       "cancel",
    "okVariant", "overlayClosable", "closeButton", "onOk",  "onCancel",
};
const sheet_props = [_][]const u8{ "open", "side", "size", "title" };

/// Where a sheet comes in from.
const sides = [_][]const u8{ "left", "right", "bottom" };
/// What its OK button is: the button variants a `<Button>` takes.
const variants = [_][]const u8{ "primary", "secondary", "ghost", "danger" };

/// `<Dialog open={confirm()} title="Clear all tasks?" ok="Clear" okVariant="danger"
/// onOk={() => …}>…</Dialog>`: a panel over the page, dimming what is behind
/// it, with its buttons under what the view puts in it.
pub fn dialog(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &dialog_props, "open, title, description, width, ok, cancel, okVariant, overlayClosable, closeButton, onOk and onCancel", "say width={440} instead");
    const open = try controls.boundPointer(e, j, "open", .boolean);
    var fields: std.ArrayList([]const u8) = .empty;
    if (try controls.words(e, j, "title", "Clear all tasks?")) |v| {
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".title = {s}", .{v}));
    }
    if (try controls.words(e, j, "description", "This cannot be undone.")) |v| {
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".description = {s}", .{v}));
    }
    try controls.numberField(e, j, "width", "width", "440", &fields);
    if (try controls.words(e, j, "ok", "Clear")) |v| {
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".ok = {s}", .{v}));
    }
    if (try controls.words(e, j, "cancel", "Keep")) |v| {
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".cancel = {s}", .{v}));
    }
    if (j.prop("okVariant")) |v| {
        const at = try controls.nameOf(e, v, "okVariant", &variants, "primary, secondary, ghost or danger");
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".ok_variant = .{s}", .{at}));
    }
    try controls.flagField(e, j, "overlayClosable", "overlay_closable", &fields);
    try controls.flagField(e, j, "closeButton", "close_button", &fields);
    // The dialog's own name is one nothing else in the view uses.
    const dlg = try e.tempName("dlg");
    e.uses_kit = true;
    try e.line("if (kit.dialog(c, {s}, {s}, {s})) |{s}| {{", .{ try e.nextId("dialog"), open.at, try emit_jsx_mod.structLiteral(e.x.a, fields.items), dlg });
    e.indent += 1;
    try e.pushScope();
    try emit_jsx_mod.children(e, j.children, .{});
    // What its buttons did: the panel and its buttons are drawn by `end`,
    // which closes the dialog itself, so the handlers run after it is shut.
    try e.line("switch ({s}.end()) {{", .{dlg});
    e.indent += 1;
    try concluded(e, j, "ok", "onOk");
    try concluded(e, j, "cancel", "onCancel");
    try e.line(".none => {{}},", .{});
    e.indent -= 1;
    try e.line("}}", .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// One of a dialog's two answers, and the handler it runs.
fn concluded(e: *emit.Emit, j: *ast.Jsx, comptime answer: []const u8, comptime prop: []const u8) diag.Error!void {
    try e.line("." ++ answer ++ " => {{", .{});
    e.indent += 1;
    try e.pushScope();
    if (j.prop(prop)) |h| try emit.handler(e, h);
    e.popScope();
    e.indent -= 1;
    try e.line("}},", .{});
}

/// `<Sheet open={panel()} side="right" size={360} title="Task">…</Sheet>`: a
/// panel slid in from an edge of the window, with its title at the top.
pub fn sheet(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &sheet_props, "open, side, size and title", "say size={360} or side=\"right\" instead");
    const open = try controls.boundPointer(e, j, "open", .boolean);
    var fields: std.ArrayList([]const u8) = .empty;
    if (j.prop("side")) |v| {
        const at = try controls.nameOf(e, v, "side", &sides, "left, right or bottom");
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".side = .{s}", .{at}));
    }
    try controls.numberField(e, j, "size", "size", "360", &fields);
    if (try controls.words(e, j, "title", "Task")) |v| {
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".title = {s}", .{v}));
    }
    // The panel's own name is one nothing else in the view uses.
    const panel = try e.tempName("panel");
    e.uses_kit = true;
    try e.line("if (kit.sheet(c, {s}, {s}, {s})) |{s}| {{", .{ try e.nextId("sheet"), open.at, try emit_jsx_mod.structLiteral(e.x.a, fields.items), panel });
    e.indent += 1;
    try e.pushScope();
    try e.line("defer {s}.end();", .{panel});
    try emit_jsx_mod.children(e, j.children, .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}
