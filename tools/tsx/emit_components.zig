//! Elements made of boxes, with the roles a screen reader reads them as:
//! `Tree` and `TreeItem`, a row whose press opens it to what is written in it;
//! `Table`, `TableRow` and `TableCell`, a table laid out by hand, since nanoui
//! draws none; and `Command`, a search box over a list of words.
//!
//! Each is layout: a chain of `ui.div` boxes (and a `ui.textField` for a
//! `Command`'s search), told apart from a plain column by what
//! `ui.access.describe` says about it — a table is a list of rows, a tree's
//! item is a row, a cell is a group.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const style = @import("style.zig");
const controls = @import("emit_controls.zig");
const emit_jsx_mod = @import("emit_jsx.zig");
const pickers = @import("emit_pickers.zig");

/// What a `<TreeItem>` takes: what it says, what it is drawn with, and the two
/// flags a row has — chosen, and open.
const item_props = [_][]const u8{ "label", "icon", "selected", "open" };
/// A `<TableRow>` is its cells, and whether it is the table's heading.
const row_props = [_][]const u8{"header"};
/// A `<TableCell>` takes the room that is left, or a width of its own.
const cell_props = [_][]const u8{"width"};
/// What a `<Command>` takes: its words, the search box's signal, and what a
/// press on one reports through.
const command_props = [_][]const u8{ "items", "value", "placeholder", "width", "onSelect", "empty" };

/// A `Command`'s choices are `items`, not `options`.
const items_wording = pickers.Wording{
    .not_array = "a <{s}>'s items are an array of strings: items={{[\"Open file\", \"Save\"]}}",
    .empty = "a <{s}> needs at least one item",
    .spread = "a <{s}>'s items are written out: a spread names no command",
    .not_item = "a <{s}>'s items are strings",
    .missing = "<{s}> needs items={{[\"a\", \"b\"]}}",
};

/// A box of the view's own, open: the name it is written under, and the text
/// its children inherit from it.
const Box = struct {
    name: []const u8,
    bits: style.TextBits,
};

/// Opens the block a box of these elements is drawn in: `head` with the
/// class's calls after it, the class read by the same table a `View`'s is.
/// The caller closes it with `shut`. `mutable` is for a box whose look is
/// changed after it is built (a selected tree row).
fn open(e: *emit.Emit, j: *ast.Jsx, head: []const u8, inherited: style.TextBits, mutable: bool) diag.Error!Box {
    var chain: std.ArrayList(u8) = .empty;
    try chain.appendSlice(e.x.a, head);
    var bits = inherited;
    if (j.prop("class") orelse j.prop("className")) |v| {
        const cls = switch (v.kind) {
            .string => |s| s,
            else => return e.x.fail(v.line, "class is a string literal", .{}),
        };
        const st = try style.parse(e.x, cls, .box, j.line);
        bits = style.TextBits.merge(inherited, st.text);
        // One colour only: whichever side named it, the class's or the one
        // the row inherits.
        if (st.text.color != null) bits.theme_color = null;
        if (st.text.theme_color != null) bits.color = null;
        for (st.calls.items) |call| try chain.appendSlice(e.x.a, call);
        if (st.hover) |h| {
            try chain.appendSlice(e.x.a, try std.fmt.allocPrint(e.x.a, ".hover(ui.Color.hex(0x{x:0>6}))", .{h}));
        }
    }
    const name = try e.tempName("d");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("{s} {s} = {s};", .{ if (mutable) "var" else "const", name, chain.items });
    try e.line("defer {s}.end();", .{name});
    return .{ .name = name, .bits = bits };
}

/// The block a box was opened in, ended.
fn shut(e: *emit.Emit) diag.Error!void {
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// The props a box of these elements takes: `class`, which the class table
/// reads, and the ones `says` lists. Anything else is refused by name, at the
/// prop, as a typo is.
fn boxProps(e: *emit.Emit, j: *ast.Jsx, known: []const []const u8, says: []const u8) diag.Error!void {
    for (j.props) |p| {
        if (emit.eq(p.name, "key") or emit.eq(p.name, "class") or emit.eq(p.name, "className")) continue;
        var taken = false;
        for (known) |k| if (emit.eq(k, p.name)) {
            taken = true;
        };
        if (!taken) return e.x.fail(p.line, "<{s}> takes {s}", .{ j.name, says });
    }
}

/// `<Tree>…</Tree>`: a column of rows, one under another, as close together as
/// a column's gap puts them.
pub fn tree(e: *emit.Emit, j: *ast.Jsx, inherited: style.TextBits) diag.Error!void {
    try boxProps(e, j, &.{}, "class");
    const t = try open(e, j, "ui.div(c).column().gap(1)", inherited, false);
    try emit_jsx_mod.children(e, j.children, t.bits);
    try shut(e);
}

/// `<TreeItem label="src" icon="folder" selected={…} open={…}>…</TreeItem>`:
/// a row whose press opens it to what is in it, drawn indented under it. The
/// children are only drawn while it is open.
pub fn treeItem(e: *emit.Emit, j: *ast.Jsx, inherited: style.TextBits) diag.Error!void {
    try controls.unknownProps(e, j, &item_props, "label, icon, selected and open", "say label=\"src\" instead");
    const label = (try controls.words(e, j, "label", "src")) orelse
        return e.x.fail(j.line, "<TreeItem> needs label=\"src\": what the row says", .{});
    const selected: ?[]const u8 = if (j.prop("selected")) |v| blk: {
        if (emit.typeOf(e, v)) |ty| if (ty != .boolean) {
            return e.x.fail(v.line, "a <TreeItem>'s selected is on or off: selected={{open() === \"main\"}}", .{});
        };
        break :blk try emit.expr(e, v);
    } else null;
    // A row with nothing in it has nothing to open: no chevron, no flag.
    const has_kids = j.children.len > 0;
    // What the row is open by: the signal it is given, or a flag of its own. A
    // flag of its own is kept by the context under this item's place in the
    // tree (`c.state`, keyed by the box that follows it), so every item has
    // one of its own, and it follows the item as the tree changes.
    var read: []const u8 = "";
    var flip: []const u8 = "";
    if (has_kids) {
        if (j.prop("open") != null) {
            const p = try controls.boundPointer(e, j, "open", .boolean);
            read = p.read;
            flip = try p.write(e.x.a, try std.fmt.allocPrint(e.x.a, "!{s}", .{p.read}));
        } else {
            const own = try e.tempName("open");
            try e.line("const {s} = c.state(bool, \"tree_open\");", .{own});
            read = try std.fmt.allocPrint(e.x.a, "{s}.*", .{own});
            flip = try std.fmt.allocPrint(e.x.a, "{s}.* = !{s}.*", .{ own, own });
        }
    }

    const item = try open(e, j, "ui.div(c).column()", inherited, false);
    const row = try open(e, j, "ui.div(c).row().itemsCenter().gap(1).rounded(4)", item.bits, selected != null);
    // Chosen: the row is tinted, so a tree shows what is picked out of it.
    if (selected) |sel| try e.line("if ({s}) {s} = {s}.bg(c.theme.track);", .{ sel, row.name, row.name });
    if (has_kids) try e.line("if ({s}.clicked()) {s};", .{ row.name, flip });
    // What the row is, for a screen reader: a row of the tree, named by its
    // label, and chosen when it is.
    var fields: std.ArrayList([]const u8) = .empty;
    try fields.append(e.x.a, ".role = .row");
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".label = {s}", .{label}));
    if (selected) |sel| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".selected = {s}", .{sel}));
    try e.line("ui.access.describe(c, {s}.index, {s});", .{ row.name, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
    if (has_kids) {
        try e.line("ui.icon(c, if ({s}) \"chevron.down\" else \"chevron.right\", .{{ .size = 12, .color = c.theme.muted }});", .{read});
    }
    // An icon's name is the app's own: any symbol nanoui draws is written as
    // it is read.
    if (j.prop("icon")) |v| {
        const name = switch (v.kind) {
            .string => |s| s,
            else => return e.x.fail(v.line, "an icon's name is a string: icon=\"folder\"", .{}),
        };
        try e.line("ui.icon(c, {s}, .{{ .size = 14 }});", .{try emit.quote(e.x.a, name)});
    }
    try e.line("ui.text(c, tsxStr(c, {s}), {s});", .{ label, try emit_jsx_mod.textOpts(e, row.bits) });
    try shut(e);
    if (has_kids) {
        try e.line("if ({s}) {{", .{read});
        e.indent += 1;
        const kids = try open(e, j, "ui.div(c).column().pl(14)", item.bits, false);
        try emit_jsx_mod.children(e, j.children, kids.bits);
        try shut(e);
        e.indent -= 1;
        try e.line("}}", .{});
    }
    try shut(e);
}

/// `<Table>…</Table>`: a bordered, rounded column of rows, as wide as what it
/// is in, clipped to its corners.
pub fn table(e: *emit.Emit, j: *ast.Jsx, inherited: style.TextBits) diag.Error!void {
    try boxProps(e, j, &.{}, "class");
    const t = try open(e, j, "ui.div(c).column().wFull().border(c.theme.border).rounded(8).clip()", inherited, false);
    // A table is a list to a screen reader, so the rows in it are read as the
    // rows of one.
    try e.line("ui.access.describe(c, {s}.index, .{{ .role = .list }});", .{t.name});
    try emit_jsx_mod.children(e, j.children, t.bits);
    try shut(e);
}

/// `<TableRow header><TableCell>Name</TableCell>…</TableRow>`: a row of cells,
/// with a line of its own under it. A heading row's words are the table's:
/// dimmed and medium, for every cell written in it.
pub fn tableRow(e: *emit.Emit, j: *ast.Jsx, inherited: style.TextBits) diag.Error!void {
    try boxProps(e, j, &row_props, "class and header");
    var header = false;
    if (j.has("header")) {
        header = if (j.prop("header")) |v| switch (v.kind) {
            .boolean => |b| b,
            else => return e.x.fail(v.line, "a <TableRow>'s header is a flag: write header, or header={{true}}", .{}),
        } else true;
    }
    var bits = inherited;
    if (header) {
        bits.weight = ".medium";
        bits.theme_color = "c.theme.muted";
        bits.color = null;
    }
    const r = try open(e, j, "ui.div(c).column()", bits, false);
    const line = try open(e, j, "ui.div(c).row().wFull().itemsCenter().px(3).py(2).gap(3)", r.bits, false);
    var fields: std.ArrayList([]const u8) = .empty;
    try fields.append(e.x.a, ".role = .row");
    if (header) try fields.append(e.x.a, ".header = true");
    try e.line("ui.access.describe(c, {s}.index, {s});", .{ line.name, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
    try emit_jsx_mod.children(e, j.children, line.bits);
    try shut(e);
    // The line under the row, edge to edge, as a column's divider is.
    try e.line("ui.divider(c);", .{});
    try shut(e);
}

/// `<TableCell>Name</TableCell>`, or `<TableCell width={120}>`: a box that
/// takes the room left in the row, or a width of its own.
pub fn tableCell(e: *emit.Emit, j: *ast.Jsx, inherited: style.TextBits) diag.Error!void {
    try boxProps(e, j, &cell_props, "class and width");
    const head = if (try controls.numberProp(e, j, "width", "120")) |w|
        try std.fmt.allocPrint(e.x.a, "ui.div(c).w({s})", .{w})
    else
        "ui.div(c).grow()";
    const cell = try open(e, j, head, inherited, false);
    try e.line("ui.access.describe(c, {s}.index, .{{ .role = .group }});", .{cell.name});
    try emit_jsx_mod.children(e, j.children, cell.bits);
    try shut(e);
}

/// `<Command items={["Open file", "Save"]} value={q()} placeholder="Search…"
/// width={320} onSelect={(i) => …} empty="Nothing found" />`: a search box over
/// a list, drawn under it. The box edits the signal's buffer, as a
/// `<TextField>` does; the rows are the items whose text holds what it says,
/// whatever the case; and a press on one reports its place in the whole list,
/// not among the rows drawn.
pub fn command(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &command_props, "items, value, placeholder, width, onSelect and empty", "say width={320} instead", "a <{s}> is empty: it draws its own field and list");
    const s = try controls.boundSignal(e, j, "value", .string);
    if (!s.text_buffer) return e.x.fail(j.line, "'{s}' is not a search box's buffer: it is bound with value={s}() where it is declared", .{ s.name, s.name });
    const list = try pickers.named(e, j, "items", items_wording);
    const nothing = try controls.words(e, j, "empty", "No results") orelse "\"No results\"";
    var width: ?[]const u8 = null;
    if (j.prop("width")) |v| {
        _ = try controls.numberOf(e, v, "width");
        width = try emit.expr(e, v);
    }

    const items = try e.tempName("items");
    const query = try e.tempName("query");
    const shown = try e.tempName("shown");
    const item = try e.tempName("item");
    const at = try e.tempName("at");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("const {s}: []const []const u8 = &.{{ {s} }};", .{ items, list });
    // What the field holds, in lower case, read once for the whole list.
    try e.line("const {s} = tsxLower(c, {s});", .{ query, try emit.signalRead(e.x.a, s) });
    var fields: std.ArrayList([]const u8) = .empty;
    if (j.prop("placeholder")) |v| {
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".placeholder = {s}", .{try controls.stringProp(e, v, "placeholder")}));
    }
    if (width) |w| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".width = .{{ .px = {s} }}", .{w}));
    try e.line("_ = ui.textField(c, &s.{s}, {s});", .{ s.name, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
    // The list under the field, as wide as it.
    const box = try e.tempName("d");
    if (width) |w| {
        try e.line("const {s} = ui.div(c).column().rounded(8).border(c.theme.border).clip().w({s});", .{ box, w });
    } else try e.line("const {s} = ui.div(c).column();", .{box});
    try e.line("defer {s}.end();", .{box});
    try e.line("var {s}: usize = 0;", .{shown});
    try e.line("for ({s}, 0..) |{s}, {s}| {{", .{ items, item, at });
    e.indent += 1;
    try e.pushScope();
    try e.line("if (tsxIndexOf(tsxLower(c, {s}), {s}) < 0) continue;", .{ item, query });
    // The row keeps the place of the item it draws: its id follows it as the
    // list is filtered.
    try e.line("ui.keyInt(c, @intCast({s}));", .{at});
    try e.line("{s} += 1;", .{shown});
    const row = try e.tempName("d");
    try e.line("const {s} = ui.div(c).row().wFull().itemsCenter().px(2).py(1).rounded(4);", .{row});
    try e.line("defer {s}.end();", .{row});
    try e.line("ui.text(c, {s}, .{{ .truncate = .ellipsis }});", .{item});
    if (j.prop("onSelect")) |h| {
        try e.line("if ({s}.clicked()) {{", .{row});
        e.indent += 1;
        try e.pushScope();
        // The item chosen, by its place in the whole list: the kit counts a
        // list as a `usize`, and a handler reads a signal's number.
        try emit.handlerWith(e, h, .{ .text = try std.fmt.allocPrint(e.x.a, "@as(i32, @intCast({s}))", .{at}), .ty = .number });
        e.popScope();
        e.indent -= 1;
        try e.line("}}", .{});
    }
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    try e.line("if ({s} == 0) ui.text(c, {s}, .{{ .color = c.theme.muted }});", .{ shown, nothing });
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

const combo_props = [_][]const u8{ "items", "value", "placeholder", "width", "onSelect", "empty" };

/// `<Combobox items={["Ada", "Bob"]} value={q()} onSelect={(i) => …} />`: a
/// field over a list that narrows as it is typed into, its highlight moved by
/// the arrow keys and taken by Return — `kit.picker`'s behaviour, drawn here.
/// The highlight is the context's, keyed by the node, so one field keeps its
/// own and a list of them does not share.
pub fn combobox(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &combo_props, "items, value, placeholder, width, onSelect and empty", "say width={240} instead", "a <{s}> is empty: it draws its own field and list");
    const s = try controls.boundSignal(e, j, "value", .string);
    if (!s.text_buffer) return e.x.fail(j.line, "'{s}' is not a search box's buffer: it is bound with value={s}() where it is declared", .{ s.name, s.name });
    const list = try pickers.named(e, j, "items", items_wording);
    const nothing = try controls.words(e, j, "empty", "No matches") orelse "\"No matches\"";
    var width: ?[]const u8 = null;
    if (j.prop("width")) |v| {
        _ = try controls.numberOf(e, v, "width");
        width = try emit.expr(e, v);
    }

    e.uses_kit = true;
    const items = try e.tempName("items");
    const shows = try e.tempName("shows");
    const active = try e.tempName("active");
    const field = try e.tempName("field");
    const query = try e.tempName("query");
    const ids = try e.tempName("ids");
    const shown = try e.tempName("shown");
    const item = try e.tempName("item");
    const at = try e.tempName("at");
    const chosen = try e.tempName("id");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("const {s}: []const []const u8 = &.{{ {s} }};", .{ items, list });
    // The list shows once the field is typed into, and goes when one is taken.
    try e.line("const {s} = c.state(bool, \"combobox_open\");", .{shows});
    try e.line("const {s} = c.state(?kit.picker.Id, \"combobox_active\");", .{active});
    var fields: std.ArrayList([]const u8) = .empty;
    if (j.prop("placeholder")) |v| {
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".placeholder = {s}", .{try controls.stringProp(e, v, "placeholder")}));
    }
    if (width) |w| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".width = .{{ .px = {s} }}", .{w}));
    try e.line("const {s} = ui.textField(c, &s.{s}, {s});", .{ field, s.name, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
    try e.line("if ({s}.changed) {s}.* = true;", .{ field, shows });
    try e.line("const {s} = tsxLower(c, {s});", .{ query, try emit.signalRead(e.x.a, s) });
    // The ids are the items' places in the whole list, so a highlight follows
    // its item as the list narrows.
    try e.line("var {s}: [{s}.len]kit.picker.Id = undefined;", .{ ids, items });
    try e.line("var {s}: usize = 0;", .{shown});
    try e.line("for ({s}, 0..) |{s}, {s}| {{", .{ items, item, at });
    e.indent += 1;
    try e.pushScope();
    try e.line("if (tsxIndexOf(tsxLower(c, {s}), {s}) < 0) continue;", .{ item, query });
    try e.line("{s}[{s}] = @intCast({s});", .{ ids, shown, at });
    try e.line("{s} += 1;", .{shown});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    try e.line("_ = kit.picker.reconcile({s}, {s}[0..{s}], .first);", .{ active, ids, shown });

    const write = try emit.signalWrite(e.x.a, s, try std.fmt.allocPrint(e.x.a, "{s}[@as(usize, @intCast({s}))]", .{ items, chosen }));
    // The keys: only while the field has the focus, and taken so the text
    // field does not also see them.
    try e.line("if ({s}.focused) {{", .{field});
    e.indent += 1;
    try e.pushScope();
    const intent = try e.tempName("intent");
    try e.line("if (kit.picker.keys(c, .{{ .consume = true }})) |{s}| {{", .{intent});
    e.indent += 1;
    try e.line("switch ({s}) {{", .{intent});
    e.indent += 1;
    try e.line(".next => _ = kit.picker.step({s}, {s}[0..{s}], .next, .wrap),", .{ active, ids, shown });
    try e.line(".previous => _ = kit.picker.step({s}, {s}[0..{s}], .previous, .wrap),", .{ active, ids, shown });
    try e.line(".activate => if ({s}.*) |{s}| {{", .{ active, chosen });
    e.indent += 1;
    try e.line("{s};", .{write});
    try e.line("{s}.* = false;", .{shows});
    if (j.prop("onSelect")) |h| {
        try emit.handlerWith(e, h, .{ .text = try std.fmt.allocPrint(e.x.a, "@as(i32, @intCast({s}))", .{chosen}), .ty = .number });
    }
    e.indent -= 1;
    try e.line("}},", .{});
    try e.line(".dismiss => {s}.* = false,", .{shows});
    e.indent -= 1;
    try e.line("}}", .{});
    e.indent -= 1;
    try e.line("}}", .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});

    // The list under the field, while it is open and has the focus.
    try e.line("if ({s}.* and {s}.focused) {{", .{ shows, field });
    e.indent += 1;
    try e.pushScope();
    const box = try e.tempName("d");
    if (width) |w| {
        try e.line("const {s} = ui.div(c).column().gap(1).p(3).rounded(8).bg(c.theme.surface).border(c.theme.border).w({s});", .{ box, w });
    } else try e.line("const {s} = ui.div(c).column().gap(1).p(3).rounded(8).bg(c.theme.surface).border(c.theme.border);", .{box});
    try e.line("defer {s}.end();", .{box});
    try e.line("if ({s} == 0) ui.text(c, {s}, .{{ .color = c.theme.muted }});", .{ shown, nothing });
    const row = try e.tempName("d");
    const it = try e.tempName("it");
    try e.line("for ({s}[0..{s}]) |{s}| {{", .{ ids, shown, chosen });
    e.indent += 1;
    try e.pushScope();
    try e.line("kit.picker.rowKey(c, 0, {s});", .{chosen});
    try e.line("const {s} = ui.div(c).row().wFull().itemsCenter().px(6).py(3).rounded(4).control();", .{row});
    try e.line("const {s} = {s}.interaction();", .{ it, row });
    try e.line("if ({s}.* != null and {s}.*.? == {s}) c.node({s}.index).style.background = c.theme.surface_hover;", .{ active, active, chosen, row });
    try e.line("defer {s}.end();", .{row});
    try e.line("ui.text(c, {s}[@as(usize, @intCast({s}))], .{{ .size = 13 }});", .{ items, chosen });
    try e.line("if ({s}.clicked) {{", .{it});
    e.indent += 1;
    try e.line("{s};", .{write});
    try e.line("{s}.* = false;", .{shows});
    if (j.prop("onSelect")) |h| {
        try emit.handlerWith(e, h, .{ .text = try std.fmt.allocPrint(e.x.a, "@as(i32, @intCast({s}))", .{chosen}), .ty = .number });
    }
    e.indent -= 1;
    try e.line("}}", .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

const carousel_props = [_][]const u8{ "value", "count", "loop", "dots", "arrows" };

/// Whether a flag an element has on by default is still on: absent, or
/// written `true`; `={false}` turns it off.
fn onByDefault(j: *ast.Jsx, name: []const u8) bool {
    const v = j.prop(name) orelse return true;
    return switch (v.kind) {
        .boolean => |b| b,
        else => true,
    };
}

/// `<Carousel value={slide()} count={3} loop>…</Carousel>`: the chrome of a
/// set of slides — a previous and a next button, and a dot for each — under
/// whatever the view drew for the one its signal holds. It writes that signal
/// itself, and wraps at the ends when `loop`. The slide is the app's to draw:
/// `{slide() === 0 && <Text>One</Text>}` and so on.
pub fn carousel(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &carousel_props, "value, count, loop, dots and arrows", "say count={3} instead");
    const s = try controls.boundSignal(e, j, "value", .number);
    const total = if (j.prop("count")) |v| try emit.expr(e, v) else return e.x.fail(j.line, "a <Carousel> needs count={{3}}: how many slides there are", .{});
    const loops = j.has("loop");
    const dots = onByDefault(j, "dots");
    const arrows = onByDefault(j, "arrows");
    const read = try emit.signalRead(e.x.a, s);
    const n = try std.fmt.allocPrint(e.x.a, "@as(i32, @intCast({s}))", .{total});
    const prev = if (loops)
        try std.fmt.allocPrint(e.x.a, "if ({s} > 0) {s} - 1 else {s} - 1", .{ read, read, n })
    else
        try std.fmt.allocPrint(e.x.a, "@max(0, {s} - 1)", .{read});
    const next = if (loops)
        try std.fmt.allocPrint(e.x.a, "if ({s} + 1 < {s}) {s} + 1 else 0", .{ read, n, read })
    else
        try std.fmt.allocPrint(e.x.a, "@min({s} + 1, {s} - 1)", .{ read, n });
    const prev_write = try emit.signalWrite(e.x.a, s, prev);
    const next_write = try emit.signalWrite(e.x.a, s, next);

    const col = try e.tempName("d");
    const bar = try e.tempName("d");
    const at = try e.tempName("at");
    const dot = try e.tempName("dot");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    // The slide first, then the chrome under it.
    try e.line("const {s} = ui.div(c).column().gap(8);", .{col});
    try e.line("defer {s}.end();", .{col});
    try emit_jsx_mod.children(e, j.children, .{});
    try e.line("const {s} = ui.div(c).row().itemsCenter().gap(8).wFull();", .{bar});
    try e.line("defer {s}.end();", .{bar});
    e.uses_kit = true;
    if (arrows) {
        try e.line("if (kit.iconButton(c, \"chevron.left\", .{{ .size = .sm }}).clicked) {s};", .{prev_write});
    }
    if (dots) {
        try e.line("for (0..@as(usize, @intCast({s}))) |{s}| {{", .{ total, at });
        e.indent += 1;
        try e.pushScope();
        try e.line("const {s} = ui.pressable(c, .{{ .width = .{{ .px = 6 }}, .height = .{{ .px = 6 }}, .radius = 3, .background = if (@as(i32, @intCast({s})) == {s}) c.theme.accent else c.theme.track }}, null);", .{ dot, at, read });
        // A pressable is a box: it is closed before its press is read.
        try e.line("c.end();", .{});
        try e.line("if ({s}.clicked) {s};", .{ dot, try emit.signalWrite(e.x.a, s, try std.fmt.allocPrint(e.x.a, "@as(i32, @intCast({s}))", .{at})) });
        e.popScope();
        e.indent -= 1;
        try e.line("}}", .{});
    }
    if (arrows) {
        try e.line("if (kit.iconButton(c, \"chevron.right\", .{{ .size = .sm }}).clicked) {s};", .{next_write});
    }
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}
