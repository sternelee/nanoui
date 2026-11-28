//! buttons did this frame is the `Result` its `end` returns.
//!
//! `Menu` and `Popover` are opened by what they wrap: a box of their own,
//! whose click flips the signal and whose `Interaction` is the anchor the
//! panel is placed against. They close as `kit` closes them — an item,
//! Escape, or a click elsewhere.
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

/// Where a panel may sit by what opened it: the kit's `Placement`, hyphenated.
const placements = [_][]const u8{ "top", "bottom", "left", "right", "top-start", "top-end", "bottom-start", "bottom-end" };

/// A `placement` prop as the kit's enum: `bottom-start` is `.bottom_start`.
/// Shared with the `HoverCard`, which is the popover's shape.
pub fn placementField(e: *emit.Emit, j: *ast.Jsx, fields: *std.ArrayList([]const u8)) diag.Error!void {
    const v = j.prop("placement") orelse return;
    const name = try controls.nameOf(e, v, "placement", &placements, "top, bottom, left, right, top-start, top-end, bottom-start or bottom-end");
    // `bottom-start` is the enum's `bottom_start`.
    const tag = try e.x.a.alloc(u8, name.len);
    for (name, 0..) |ch, i| tag[i] = if (ch == '-') '_' else ch;
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".placement = .{s}", .{tag}));
}

/// The props a `<Tooltip>` takes.
const tooltip_props = [_][]const u8{ "text", "placement", "delay" };

/// `<Tooltip text="Save"><Button …>Save</Button></Tooltip>`: the label the
/// pointer finds by resting on what the element wraps. The trigger is drawn
/// inside a box of its own, whose `Interaction` is the anchor the label is
/// placed against and the hover it waits on; a click still reaches the child,
/// because the framework's hot node is the innermost one.
pub fn tooltip(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &tooltip_props, "text, placement and delay", "it draws no box of its own: it wraps what the pointer rests on");
    const text = (try controls.words(e, j, "text", "Save")) orelse
        return e.x.fail(j.line, "a <Tooltip> needs text=\"Save\": the words it shows", .{});
    if (j.children.len != 1) return e.x.fail(j.line, "a <Tooltip> wraps one element: what the pointer rests on", .{});
    switch (j.children[0]) {
        .element => {},
        else => return e.x.fail(j.line, "a <Tooltip> wraps an element: its own words are its text", .{}),
    }
    var fields: std.ArrayList([]const u8) = .empty;
    try placementField(e, j, &fields);
    // Seconds, so a decimal: `0.5`, not only a whole number.
    if (j.prop("delay")) |v| {
        const n = switch (v.kind) {
            .number, .decimal => |x| try std.fmt.allocPrint(e.x.a, "{d}", .{x}),
            else => return e.x.fail(v.line, "delay is a number of seconds: delay={{0.5}}", .{}),
        };
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".delay = {s}", .{n}));
    }

    const box = try e.tempName("tip");
    const anchor = try e.tempName("over");
    try e.line("{{", .{});
    e.indent += 1;
    try e.line("const {s} = ui.div(c).row();", .{box});
    try e.line("const {s} = {s}.interaction();", .{ anchor, box });
    try e.pushScope();
    try emit_jsx_mod.children(e, j.children, .{});
    e.popScope();
    try e.line("{s}.end();", .{box});
    e.uses_kit = true;
    try e.line("kit.tooltip(c, {s}, {s}, {s});", .{ anchor, text, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
    e.indent -= 1;
    try e.line("}}", .{});
}

/// The box a panel wraps its trigger in, once it is opened: a row of its
/// own, and the names it is written under.
const Trigger = struct {
    /// The row the trigger is drawn in.
    box: []const u8,
    /// Its `Interaction`: the anchor the panel is placed against, and the
    /// click that opens the panel.
    over: []const u8,
};

/// The trigger's own box, opened: the panel is placed against its
/// `Interaction`, and its click is the panel's toggle. The caller closes the
/// block it opens.
fn trigger(e: *emit.Emit, j: *ast.Jsx, comptime prefix: []const u8) diag.Error!Trigger {
    const box = try e.tempName(prefix);
    const over = try e.tempName("over");
    try e.line("{{", .{});
    e.indent += 1;
    try e.line("const {s} = ui.div(c).row();", .{box});
    try e.line("const {s} = {s}.interaction();", .{ over, box });
    try e.pushScope();
    try emit_jsx_mod.children(e, j.children, .{});
    e.popScope();
    return .{ .box = box, .over = over };
}

/// The trigger's box ended, and the signal flipped by a click on it. A
/// click on a button inside it is that button's own, since the framework's
/// hot node is the innermost one.
fn toggled(e: *emit.Emit, t: Trigger, open: controls.Pointer) diag.Error!void {
    try e.line("{s}.end();", .{t.box});
    const now = try std.fmt.allocPrint(e.x.a, "!{s}", .{open.read});
    try e.line("if ({s}.clicked) {s};", .{ t.over, try open.write(e.x.a, now) });
}

/// The one element a panel is opened by, refused by count and by kind: a
/// menu is not a box, so what is written in it is what it wraps.
fn openedBy(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const says = "a <{s}> wraps one element: what opens it";
    if (j.children.len != 1) return e.x.fail(j.line, says, .{j.name});
    switch (j.children[0]) {
        .element => {},
        else => return e.x.fail(j.line, says, .{j.name}),
    }
}

/// What a `<Menu>` takes: the signal it is open by, the items its panel
/// lists, where it sits, how wide it is, and the item chosen.
const menu_props = [_][]const u8{ "open", "items", "placement", "width", "glass", "onSelect" };
/// What a `<Popover>` takes: the signal it is open by, what it shows, and
/// how the kit draws it.
const popover_props = [_][]const u8{ "open", "content", "placement", "width", "padding", "gap", "dismissable", "glass" };

/// `<Menu open={m()} items={[{ label: "Rename" }]} onSelect={(i) => …}>…</Menu>`:
/// a list of what can be done, opening by a click on what it wraps and
/// closing by the item chosen (which `kit.menu` does itself).
pub fn menu(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &menu_props, "open, items, placement, width, glass and onSelect", "put it on what opens it: the panel is the kit's");
    const open = try controls.boundPointer(e, j, "open", .boolean);
    try openedBy(e, j);
    var fields: std.ArrayList([]const u8) = .empty;
    try placementField(e, j, &fields);
    try controls.numberField(e, j, "width", "width", "220", &fields);
    try controls.flagField(e, j, "glass", "glass", &fields);

    const t = try trigger(e, j, "mnu");
    try toggled(e, t, open);
    // The list is the kit's own type, which no array literal of a view
    // names: it is written here, item by item.
    const items = try e.tempName("items");
    try e.line("const {s}: []const kit.MenuItem = {s};", .{ items, try menuItems(e, j) });
    e.uses_kit = true;
    const opts = try emit_jsx_mod.structLiteral(e.x.a, fields.items);
    if (j.has("onSelect") and j.prop("onSelect") == null) return e.x.fail(j.line, "a <Menu>'s onSelect is a function: onSelect={{(i) => …}}", .{});
    if (j.prop("onSelect")) |h| {
        // The item chosen, by its place in the list: the kit counts it as a
        // `usize`, and a handler reads it as the number a signal holds.
        const at = try e.tempName("at");
        const chosen = try std.fmt.allocPrint(e.x.a, "@as(i32, @intCast({s}))", .{at});
        try e.line("if (kit.menu(c, {s}, {s}, {s}.rect, {s}, {s})) |{s}| {{", .{ try e.nextId("menu"), open.at, t.over, items, opts, at });
        e.indent += 1;
        try e.pushScope();
        // A handler that ignores the item chosen never reads the capture,
        // and Zig refuses a capture nothing reads: it is discarded when it
        // went unread.
        const wrote = e.out.items.len;
        try emit.handlerWith(e, h, .{ .text = chosen, .ty = .number });
        if (std.mem.indexOf(u8, e.out.items[wrote..], at) == null) try e.line("_ = {s};", .{at});
        e.popScope();
        e.indent -= 1;
        try e.line("}}", .{});
    } else try e.line("_ = kit.menu(c, {s}, {s}, {s}.rect, {s}, {s});", .{ try e.nextId("menu"), open.at, t.over, items, opts });
    e.indent -= 1;
    try e.line("}}", .{});
}

/// `<Popover open={p()} content={<Column …>…</Column>}>…</Popover>`: a panel
/// of anything, opening by a click on what it wraps, closed by Escape or a
/// click elsewhere.
pub fn popover(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &popover_props, "open, content, placement, width, padding, gap, dismissable and glass", "put it on what opens it, or on content");
    const open = try controls.boundPointer(e, j, "open", .boolean);
    try openedBy(e, j);
    const content = j.prop("content") orelse
        return e.x.fail(j.line, "a <Popover> needs content={{<Column …>…</Column>}}: what it shows", .{});
    // An element used as a value is refused everywhere else, and rightly so:
    // it is written as a child. Here it is drawn, not held, so the exception
    // lives at this prop: it hands the element to the same `children()` a
    // child goes through, and `emit_expr` is left alone.
    const panel = switch (content.kind) {
        .jsx => |el| el,
        else => return e.x.fail(content.line, "a <Popover>'s content is an element: content={{<Column …>…</Column>}}", .{}),
    };
    var fields: std.ArrayList([]const u8) = .empty;
    try placementField(e, j, &fields);
    try controls.numberField(e, j, "width", "width", "240", &fields);
    try controls.numberField(e, j, "padding", "padding", "12", &fields);
    try controls.numberField(e, j, "gap", "gap", "6", &fields);
    try controls.flagField(e, j, "dismissable", "dismissable", &fields);
    try controls.flagField(e, j, "glass", "glass", &fields);

    const t = try trigger(e, j, "pop");
    try toggled(e, t, open);
    e.uses_kit = true;
    const pop = try e.tempName("pop");
    try e.line("if (kit.popover(c, {s}, {s}, {s}.rect, {s})) |{s}| {{", .{ try e.nextId("popover"), open.at, t.over, try emit_jsx_mod.structLiteral(e.x.a, fields.items), pop });
    e.indent += 1;
    try e.pushScope();
    try e.line("defer {s}.end();", .{pop});
    try emit_jsx_mod.children(e, &.{.{ .element = panel }}, .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    e.indent -= 1;
    try e.line("}}", .{});
}

/// A `<Menu>`'s `items` as the kit's list: `&.{ .{ .label = "Rename" }, … }`.
fn menuItems(e: *emit.Emit, j: *ast.Jsx) diag.Error![]const u8 {
    const says = "a <Menu>'s items are written out: items={{[{{ label: \"Rename\" }}]}}";
    const v = j.prop("items") orelse return e.x.fail(j.line, says, .{});
    const items = switch (v.kind) {
        .array => |list| list,
        else => return e.x.fail(v.line, says, .{}),
    };
    if (items.len == 0) return "&.{}";
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(e.x.a, "&.{ ");
    for (items, 0..) |item, i| {
        const ex = switch (item) {
            .expr => |x| x,
            .spread => return e.x.fail(v.line, "a <Menu>'s items are written one by one: no spread in them", .{}),
        };
        if (ex.kind != .object) return e.x.fail(ex.line, "each of a <Menu>'s items is an object: {{ label: \"Rename\" }}", .{});
        if (ex.kind.object.spread != null) return e.x.fail(ex.line, "a <Menu>'s item is written out: no spread in one", .{});
        if (i > 0) try out.appendSlice(e.x.a, ", ");
        try out.appendSlice(e.x.a, try menuItem(e, ex));
    }
    try out.appendSlice(e.x.a, " }");
    return out.items;
}

/// One of a menu's items: its words and the flags it shows.
fn menuItem(e: *emit.Emit, ex: *ast.Expr) diag.Error![]const u8 {
    var fields: std.ArrayList([]const u8) = .empty;
    for (ex.kind.object.fields) |f| {
        if (emit.eq(f.name, "label") or emit.eq(f.name, "icon") or emit.eq(f.name, "shortcut")) {
            const words = try controls.stringProp(e, f.value, try std.fmt.allocPrint(e.x.a, "a menu item's {s}", .{f.name}));
            try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".{s} = {s}", .{ f.name, words }));
        } else if (emit.eq(f.name, "danger") or emit.eq(f.name, "disabled") or emit.eq(f.name, "separator")) {
            const on = switch (f.value.kind) {
                .boolean => |b| if (b) "true" else "false",
                else => return e.x.fail(f.value.line, "a menu item's {s} is on or off: {s}: true", .{ f.name, f.name }),
            };
            try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".{s} = {s}", .{ f.name, on }));
        } else if (emit.eq(f.name, "checked")) {
            // A checkmark is the kit's, but which of an item's two states it
            // says (`checked: false` keeps the room for one) is not written yet.
            return e.x.fail(f.line, "a menu item's checked is not written here: an item is its label, icon and shortcut, and the danger, disabled and separator flags", .{});
        } else return e.x.fail(f.line, "'{s}' is not a menu item's field: label, icon, shortcut, danger, disabled or separator", .{f.name});
    }
    return emit_jsx_mod.structLiteral(e.x.a, fields.items);
}

const overlay_props = [_][]const u8{ "open", "width", "dismissable" };

/// `<Overlay open={x()} width={360}>…</Overlay>`: what is in it over the whole
/// window, dimmed behind, a press on the dimming or Escape shutting it. It
/// writes the signal it is bound to, so the app reads the same one.
pub fn overlay(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &overlay_props, "open, width and dismissable", "say width={360} instead");
    const open = try controls.boundPointer(e, j, "open", .boolean);
    var width: ?[]const u8 = null;
    if (j.prop("width")) |v| {
        _ = try controls.numberOf(e, v, "width");
        width = try emit.expr(e, v);
    }
    const shut = try open.write(e.x.a, "false");
    const dismissable = if (j.prop("dismissable")) |v| switch (v.kind) {
        .boolean => |b| b,
        else => return e.x.fail(v.line, "dismissable is a flag: dismissable={{false}}", .{}),
    } else true;

    try e.line("if ({s}) {{", .{open.read});
    e.indent += 1;
    try e.pushScope();
    try e.line("if (c.shortcut(.{{ .key = ui.Shortcut.escape }})) {s};", .{shut});
    const dim = try e.tempName("d");
    const it = try e.tempName("it");
    const panel = try e.tempName("d");
    // The dimming is the window's own box on a layer over everything; what the
    // overlay holds is centred in it and blocks the clicks behind.
    try e.line("const {s} = ui.div(c).fixed().offset(0, 0).w(c.size.w).h(c.size.h).itemsCenter().justifyCenter().bg(c.theme.background.alpha(0.45)).layer(20).occlude();", .{dim});
    try e.line("const {s} = {s}.interaction();", .{ it, dim });
    if (dismissable) try e.line("if ({s}.clicked) {s};", .{ it, shut });
    const head = if (width) |w| blk: {
        break :blk try std.fmt.allocPrint(e.x.a, "ui.div(c).column().w({s}).p(16).gap(10).rounded(12).bg(c.theme.surface).border(c.theme.border).shadowMd().occlude()", .{w});
    } else "ui.div(c).column().p(16).gap(10).rounded(12).bg(c.theme.surface).border(c.theme.border).shadowMd().occlude()";
    try e.line("const {s} = {s};", .{ panel, head });
    try emit_jsx_mod.children(e, j.children, .{});
    try e.line("{s}.end();", .{panel});
    try e.line("{s}.end();", .{dim});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}
