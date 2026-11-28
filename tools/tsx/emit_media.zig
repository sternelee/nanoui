//! What a screen shows that is not a widget: a document, a link, a card that
//! opens on hover, a one-time code's cells, and an alert.
//!
//! None of the five is a widget of the framework's, so each is a box or a
//! call of its own: `ui.markdown` draws a document, `ui.pressable` a link,
//! `kit.popover` a panel the pointer finds, and `kit.dialog` an alert with
//! one button. What the pointer does — a press, a rest, a typed digit — is
//! read the way the rest of the view reads it: an `Interaction`, a signal,
//! or the `TextBuffer` a field edits.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const controls = @import("emit_controls.zig");
const emit_jsx_mod = @import("emit_jsx.zig");
const overlay = @import("emit_overlay.zig");

/// What a `<TextView>` takes: the document it draws.
const text_view_props = [_][]const u8{"text"};

/// `<TextView text={doc()} />`: a document in Markdown — bold, italics,
/// inline code, headings, bullets and fenced code — drawn by `ui.markdown`
/// at a plain 14, wrapped. The box it is drawn in is what a screen reader
/// reads, since the Markdown is spans rather than one string the framework
/// names: `ui.access.describe` publishes the words there.
pub fn textView(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &text_view_props, "text", "it draws a document of its own: put it in a <Column class=\"…\">", "a <{s}> is empty: it draws the Markdown of its text");
    const v = j.prop("text") orelse
        return e.x.fail(j.line, "a <TextView> needs text={{doc()}}: the Markdown it draws", .{});
    if (emit.typeOf(e, v)) |ty| if (ty != .string) {
        return e.x.fail(v.line, "a <TextView>'s text is a string: text={{doc()}}", .{});
    };
    const doc = try e.tempName("doc");
    const box = try e.tempName("d");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("const {s} = tsxStr(c, {s});", .{ doc, try emit.expr(e, v) });
    try e.line("const {s} = ui.div(c).column();", .{box});
    try e.line("defer {s}.end();", .{box});
    try e.line("ui.access.describe(c, {s}.index, .{{ .role = .static_text, .label = {s} }});", .{ box, doc });
    try e.line("ui.markdown.view(c, {s}, .{{ .size = 14, .wrap = true }}, .{{}});", .{doc});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// What a `<Link>` takes: the press its words are. `href` is not one of
/// them, and is refused by name, since there is nothing to open it with.
const link_props = [_][]const u8{"onPress"};

/// `<Link onPress={() => …}>Open the docs</Link>`: its words, underlined and
/// in the accent's colour, as a press target. `TextStyle` has no underline,
/// but a rich text's spans do, so the words are drawn as one span of them —
/// the framework's own way of saying "this is a link". A click is the
/// handler's; without one the words are still drawn, and press nothing.
pub fn link(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    if (j.has("href")) {
        const line = if (j.prop("href")) |v| v.line else j.line;
        return e.x.fail(line, "a <Link>'s href: the framework has no way to open one: give onPress", .{});
    }
    try controls.unknownProps(e, j, &link_props, "onPress", "it draws words of its own: put a class on what wraps it");
    const words = try e.tempName("words");
    const box = try e.tempName("d");
    const press = j.prop("onPress");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("const {s} = tsxStr(c, {s});", .{ words, try emit.title(e, j) });
    if (press != null) {
        try e.line("const {s} = ui.pressable(c, .{{}}, null);", .{box});
    } else try e.line("_ = ui.pressable(c, .{{}}, null);", .{});
    try e.line("ui.richText(c, {s}, &.{{.{{ .start = 0, .end = @intCast({s}.len), .underline = true }}}}, .{{ .size = 14, .color = c.theme.accent }});", .{ words, words });
    // A pressable is a box: it is closed before its press is read.
    try e.line("c.end();", .{});
    if (press) |h| {
        try e.line("if ({s}.clicked) {{", .{box});
        e.indent += 1;
        try emit.handler(e, h);
        e.indent -= 1;
        try e.line("}}", .{});
    }
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// What a `<HoverCard>` takes: the panel it shows, where it sits, how wide it
/// is, and how long the pointer rests before it opens.
const hover_card_props = [_][]const u8{ "content", "placement", "width", "delay" };

/// `<HoverCard content={<Column …>…</Column>}>…trigger…</HoverCard>`: a panel
/// of anything, which opens once the pointer has rested on the element it
/// wraps for `delay` seconds (0.4 unless it says) and shuts when it leaves.
/// It is the `Popover`'s shape — a row round the trigger, whose `Interaction`
/// is the anchor — and the pointer's rest is `motion.number` climbing to 1
/// over `delay`, the way `kit.tooltip` waits. Whether it is open is the
/// context's, keyed by the node, so one card does not open another.
pub fn hoverCard(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &hover_card_props, "content, placement, width and delay", "put it on what opens it, or on content");
    const says = "a <HoverCard> wraps one element: what the pointer rests on";
    if (j.children.len != 1) return e.x.fail(j.line, says, .{});
    switch (j.children[0]) {
        .element => {},
        else => return e.x.fail(j.line, says, .{}),
    }
    const content = j.prop("content") orelse
        return e.x.fail(j.line, "a <HoverCard> needs content={{<Column …>…</Column>}}: the panel it opens", .{});
    // An element used as a value is refused everywhere else: here it is
    // drawn, not held, and goes through the same `children()` a child does.
    const panel = switch (content.kind) {
        .jsx => |el| el,
        else => return e.x.fail(content.line, "a <HoverCard>'s content is an element: content={{<Column …>…</Column>}}", .{}),
    };
    var fields: std.ArrayList([]const u8) = .empty;
    try overlay.placementField(e, j, &fields);
    try controls.numberField(e, j, "width", "width", "260", &fields);
    // Seconds, so a decimal: `0.5`, not only a whole number.
    var delay: []const u8 = "0.4";
    if (j.prop("delay")) |v| {
        delay = switch (v.kind) {
            .number, .decimal => |x| try std.fmt.allocPrint(e.x.a, "{d}", .{x}),
            else => return e.x.fail(v.line, "delay is a number of seconds: delay={{0.4}}", .{}),
        };
    }

    const id = try e.nextId("popover");
    const box = try e.tempName("hov");
    const over = try e.tempName("over");
    const open = try e.tempName("open");
    const rested = try e.tempName("rested");
    const pop = try e.tempName("pop");
    try e.line("{{", .{});
    e.indent += 1;
    try e.line("const {s} = ui.div(c).row();", .{box});
    try e.line("const {s} = {s}.interaction();", .{ over, box });
    try e.pushScope();
    try emit_jsx_mod.children(e, j.children, .{});
    e.popScope();
    try e.line("{s}.end();", .{box});
    // How long the pointer has rested, as a number climbing to 1: the card is
    // open from the moment it arrives until the pointer leaves.
    try e.line("const {s} = c.state(bool, \"hovercard_open\");", .{open});
    try e.line("const {s} = motion.number(c, \"hovercard_rested\", if ({s}.hovered) 1 else 0, if ({s}.hovered) .{{ .tween = .{{ .duration = {s}, .ease = .linear }} }} else .instant);", .{ rested, over, over, delay });
    try e.line("{s}.* = {s}.hovered and {s} >= 0.999;", .{ open, over, rested });
    e.uses_kit = true;
    try e.line("if (kit.popover(c, {s}, {s}, {s}.rect, {s})) |{s}| {{", .{ id, open, over, try emit_jsx_mod.structLiteral(e.x.a, fields.items), pop });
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

/// What an `<OtpInput>` takes: the string its cells show, and how many there
/// are.
const otp_props = [_][]const u8{ "value", "length" };

/// `<OtpInput value={code()} length={6} />`: a row of cells, a typed
/// character in each, over one string.
///
/// `value` is a signal the caller declares — `const code = signal("")` — read
/// here as the string it holds. It is not made a `TextBuffer` the way a
/// `<TextField>`'s is, since that is `findTextFields`' business (`Command`'s
/// and `Combobox`'s are there too) and it is not this file's to change. So
/// the signal is read, and refused when it is not a string; and the typing
/// is taken by a field only when the signal *is* a buffer, which a
/// `<TextField value={code()} />` in the view declares. Without one the cells
/// show what the signal holds and nothing types into it.
pub fn otpInput(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &otp_props, "value and length", "it draws cells of its own: put a class on what wraps it", "an <{s}> is empty: it draws its cells");
    const v = j.prop("value") orelse
        return e.x.fail(j.line, "an <OtpInput> needs value={{code()}}: the string signal its cells show", .{});
    if (v.kind != .call or v.kind.call.callee.kind != .ident or v.kind.call.args.len != 0) {
        return e.x.fail(v.line, "an <OtpInput>'s value is a signal read: value={{code()}}", .{});
    }
    const name = v.kind.call.callee.kind.ident;
    const s = e.signal(name) orelse
        return e.x.fail(v.line, "'{s}' is not a signal: <OtpInput>'s value is the string signal its cells show", .{name});
    if (s.ty != .string) {
        return e.x.fail(v.line, "'{s}' holds a {s}: <OtpInput>'s value is a string", .{ s.name, controls.typeName(s.ty) });
    }
    // Six cells unless it says: a whole number written out, so the count is
    // known here — the cells' room and the field's are added up from it.
    var count: f32 = 6;
    if (j.prop("length")) |lv| {
        _ = try controls.numberProp(e, j, "length", "6");
        count = try controls.numberOf(e, lv, "length");
    }
    const cells: u32 = @intFromFloat(@max(count, 0));
    const at_most = try std.fmt.allocPrint(e.x.a, "{d}", .{cells});
    // The room the field takes: the cells and the gaps between them.
    const wide: i64 = if (cells == 0) 0 else 36 * @as(i64, cells) + 8 * (@as(i64, cells) - 1);

    const code = try e.tempName("code");
    const row = try e.tempName("d");
    const cell = try e.tempName("d");
    const at = try e.tempName("at");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("const {s} = {s};", .{ code, try emit.signalRead(e.x.a, s) });
    // A buffer is what a field edits, so the cells and the field are a column
    // while there is one; without it the cells stand alone.
    var column: []const u8 = "";
    if (s.text_buffer) {
        column = try e.tempName("d");
        try e.line("const {s} = ui.div(c).column().gap(6);", .{column});
        try e.line("defer {s}.end();", .{column});
    }
    try e.line("const {s} = ui.div(c).row().gap(8);", .{row});
    // The cells are the row's own; a buffer's row is ended by the field
    // under it, while a plain signal's shows the cells alone.
    if (!s.text_buffer) try e.line("defer {s}.end();", .{row});
    try e.line("for (0..{s}) |{s}| {{", .{ at_most, at });
    e.indent += 1;
    try e.pushScope();
    try e.line("const {s} = ui.div(c).w(36).h(44).itemsCenter().justifyCenter().rounded(8).border(c.theme.border);", .{cell});
    try e.line("defer {s}.end();", .{cell});
    // One byte a cell: a code is digits, and a cell past its end is empty.
    try e.line("ui.text(c, tsxSlice({s}, @intCast({s}), @intCast({s} + 1)), .{{ .mono = true, .size = 16 }});", .{ code, at, at });
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    if (s.text_buffer) {
        // The field takes the typing, under the cells that show it.
        try e.line("{s}.end();", .{row});
        try e.line("_ = ui.textField(c, &s.{s}, .{{ .bare = true, .mono = true, .width = .{{ .px = {d} }} }});", .{ s.name, wide });
    }
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// What an `<AlertDialog>` takes: the signal it is open by, its two lines of
/// words, the one button's, and what that button does.
const alert_props = [_][]const u8{ "open", "title", "message", "ok", "onOk" };

/// `<AlertDialog open={sure()} title="Delete?" message="This cannot be undone."
/// ok="Delete" onOk={() => …} />`: `kit.dialog` with one button. `cancel` is
/// left empty, so the only way out is the alert's own word — or Escape, or a
/// click on the dimming, which the kit closes it with. Its words are props
/// rather than children: a message is a line, not a view.
pub fn alertDialog(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &alert_props, "open, title, message, ok and onOk", "the panel is the kit's: put it on what shows it", "an <{s}> is empty: its words are title and message");
    const open = try controls.boundPointer(e, j, "open", .boolean);
    if (j.has("onOk") and j.prop("onOk") == null) {
        return e.x.fail(j.line, "an <AlertDialog>'s onOk is a function: onOk={{() => …}}", .{});
    }
    var fields: std.ArrayList([]const u8) = .empty;
    if (try controls.words(e, j, "title", "Delete?")) |t| {
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".title = {s}", .{t}));
    }
    if (try controls.words(e, j, "message", "This cannot be undone.")) |m| {
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".description = {s}", .{m}));
    }
    if (try controls.words(e, j, "ok", "Delete")) |o| {
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".ok = {s}", .{o}));
    }
    // One button: no second way out but Escape.
    try fields.append(e.x.a, ".cancel = \"\"");

    const dlg = try e.tempName("dlg");
    e.uses_kit = true;
    try e.line("if (kit.dialog(c, {s}, {s}, {s})) |{s}| {{", .{ try e.nextId("dialog"), open.at, try emit_jsx_mod.structLiteral(e.x.a, fields.items), dlg });
    e.indent += 1;
    try e.pushScope();
    // What the button did: the panel and the button are drawn by `end`, which
    // closes the dialog itself, so the handler runs after it is shut.
    try e.line("switch ({s}.end()) {{", .{dlg});
    e.indent += 1;
    if (j.prop("onOk")) |h| {
        try e.line(".ok => {{", .{});
        e.indent += 1;
        try e.pushScope();
        try emit.handler(e, h);
        e.popScope();
        e.indent -= 1;
        try e.line("}},", .{});
    } else try e.line(".ok => {{}},", .{});
    // Escape and the dimming close it with no answer at all; there is no
    // cancel button to answer with one.
    try e.line("else => {{}},", .{});
    e.indent -= 1;
    try e.line("}}", .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}
