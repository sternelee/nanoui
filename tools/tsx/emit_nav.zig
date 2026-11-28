//! Moving between what a screen shows: `Tabs`, a row of choices with a marker
//! that slides to the one chosen, and `Pagination`, the pages either side of
//! the one the app is on. Both are `kit` widgets bound to the signal that
//! holds the choice: what the widget reports is written back through it, and
//! `onChange` is given the signal's new value, after the write.
//!
//! Opened and closed, rather than chosen: `Collapsible`, a titled section that
//! opens to what is in it while its signal is true, and `Accordion`, one
//! section of a set, of which one — or none — is open.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const controls = @import("emit_controls.zig");
const emit_jsx_mod = @import("emit_jsx.zig");
const pickers = @import("emit_pickers.zig");

const tab_props = [_][]const u8{ "items", "value", "variant", "size", "onChange" };
const page_props = [_][]const u8{ "value", "pages", "onChange" };
const collapse_props = [_][]const u8{ "title", "open" };
const accordion_props = [_][]const u8{ "title", "index", "value" };

const variants = [_][]const u8{ "underline", "pill", "segmented", "outline", "glass" };
const sizes = [_][]const u8{ "xs", "sm", "md", "lg" };

/// A `Tabs`'s choices are `items`, not `options`.
const item_wording = pickers.Wording{
    .not_array = "a <{s}>'s items are an array of strings: items={{[\"All\", \"Open\"]}}",
    .empty = "a <{s}> needs at least one item",
    .spread = "a <{s}>'s items are written out: a spread names no tab",
    .not_item = "a <{s}>'s items are strings",
    .missing = "<{s}> needs items={{[\"a\", \"b\"]}}",
};

/// `<Tabs items={["All", "Open"]} value={filter()} variant="pill" size="sm" />`:
/// one of a few, with a marker under or behind the one the signal holds.
pub fn tabs(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &tab_props, "items, value, variant, size and onChange", "say size=\"sm\" or variant=\"pill\" instead", "a <{s}> is empty: it draws its tabs");
    const s = try controls.boundSignal(e, j, "value", null);
    const list = try pickers.named(e, j, "items", item_wording);
    var fields: std.ArrayList([]const u8) = .empty;
    if (j.prop("variant")) |v| {
        const at = try controls.nameOf(e, v, "variant", &variants, "underline, pill, segmented, outline or glass");
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".variant = .{s}", .{at}));
    }
    if (j.prop("size")) |v| {
        const at = try controls.nameOf(e, v, "size", &sizes, "xs, sm, md or lg");
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".size = .{s}", .{at}));
    }
    // A string is matched against the tabs, a union by its tag, and a number
    // is the index — the first tab when it is below zero, as a `Segmented`'s.
    const union_values = if (s.ty == .name) e.types.unionValues(s.ty.name) else null;
    const by_index = s.ty == .number;
    if (!by_index and s.ty != .string and union_values == null) {
        return e.x.fail(j.line, "a <Tabs>'s value signal holds a string, a union or a number, not a {s}", .{controls.typeName(s.ty)});
    }
    const read = if (union_values != null)
        try std.fmt.allocPrint(e.x.a, "@tagName({s})", .{try emit.signalRead(e.x.a, s)})
    else
        try emit.signalRead(e.x.a, s);
    const write = if (union_values != null)
        try emit.signalWrite(e.x.a, s, try std.fmt.allocPrint(e.x.a, "tsxTag({s}, items[chosen])", .{s.ty.name}))
    else if (by_index)
        try emit.signalWrite(e.x.a, s, "@intCast(chosen)")
    else
        try emit.signalWrite(e.x.a, s, "items[chosen]");
    e.uses_kit = true;
    try e.line("{{", .{});
    e.indent += 1;
    try e.line("const items: []const []const u8 = &.{{ {s} }};", .{list});
    if (by_index) {
        try e.line("var chosen: usize = if ({s} < 0) 0 else @min(@as(usize, @intCast({s})), items.len - 1);", .{ read, read });
    } else {
        try e.line("var chosen: usize = 0;", .{});
        try e.line("for (items, 0..) |o, at| {{", .{});
        e.indent += 1;
        try e.line("if (std.mem.eql(u8, {s}, o)) {{", .{read});
        e.indent += 1;
        try e.line("chosen = at;", .{});
        try e.line("break;", .{});
        e.indent -= 1;
        try e.line("}}", .{});
        e.indent -= 1;
        try e.line("}}", .{});
    }
    try e.line("if (kit.tabs(c, items, &chosen, {s})) {{", .{try emit_jsx_mod.structLiteral(e.x.a, fields.items)});
    e.indent += 1;
    try e.pushScope();
    try e.line("{s};", .{write});
    if (j.prop("onChange")) |h| try emit.handlerWith(e, h, .{ .text = try emit.signalRead(e.x.a, s), .ty = s.ty });
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    e.indent -= 1;
    try e.line("}}", .{});
}

/// `<Pagination value={page()} pages={8} onChange={(p) => …} />`: the pages
/// either side of the one held, counting from zero.
pub fn pagination(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &page_props, "value, pages and onChange", "it draws its own buttons", "a <{s}> is empty: it draws its own buttons");
    const s = try controls.boundSignal(e, j, "value", .number);
    const pages = j.prop("pages") orelse return e.x.fail(j.line, "<Pagination> needs pages={{8}}: how many pages there are", .{});
    const count = try countOf(e, pages);
    e.uses_kit = true;
    // The widget edits a `usize` of its own; the signal holds the app's
    // number, cast in and back out.
    try e.line("{{", .{});
    e.indent += 1;
    try e.line("var page: usize = @intCast({s});", .{try emit.signalRead(e.x.a, s)});
    try e.line("if (kit.pagination(c, &page, {s})) {{", .{count});
    e.indent += 1;
    try e.pushScope();
    try e.line("{s};", .{try emit.signalWrite(e.x.a, s, "@intCast(page)")});
    if (j.prop("onChange")) |h| try emit.handlerWith(e, h, .{ .text = try emit.signalRead(e.x.a, s), .ty = s.ty });
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    e.indent -= 1;
    try e.line("}}", .{});
}

/// How many pages: the `usize` the widget counts in. A literal already is
/// one; a value of the frame is cast.
fn countOf(e: *emit.Emit, v: *ast.Expr) diag.Error![]const u8 {
    switch (v.kind) {
        .number, .decimal => return emit.expr(e, v),
        else => {},
    }
    if (emit.typeOf(e, v)) |ty| if (ty != .number) return e.x.fail(v.line, "pages is a number: pages={{8}}", .{});
    return std.fmt.allocPrint(e.x.a, "@intCast({s})", .{try emit.expr(e, v)});
}

/// `<Collapsible title="Details" open={show()}>…</Collapsible>`: a titled
/// section that closes to its title and opens to what is in it, the height
/// of what the view puts in it.
pub fn collapsible(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &collapse_props, "title and open", "say title=\"Details\" instead");
    const open = try controls.boundPointer(e, j, "open", .boolean);
    const title = try controls.words(e, j, "title", "Details") orelse return e.x.fail(j.line, "<Collapsible> needs title=\"Details\": what it is called", .{});
    // The section's own name is one nothing else in the view uses: a local
    // of the app's may be called `sec` too.
    const sec = try e.tempName("sec");
    e.uses_kit = true;
    try e.line("if (kit.collapsible(c, {s}, {s}, {s})) |{s}| {{", .{ try e.nextId("collapsible"), title, open.at, sec });
    e.indent += 1;
    try e.pushScope();
    try e.line("defer {s}.end();", .{sec});
    try emit_jsx_mod.children(e, j.children, .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// `<Accordion title="Details" index={0} value={open_section()}>…</Accordion>`:
/// section `index` of a set, open while the signal holds `index`; a value
/// below zero has them all closed, and clicking one opens it.
pub fn accordion(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &accordion_props, "title, index and value", "say title=\"Details\" instead");
    const open = try controls.boundPointer(e, j, "value", .number);
    if (emit.eq(open.zig_type, "f32") or emit.eq(open.zig_type, "f64")) {
        return e.x.fail(j.line, "'{s}' holds an {s}: an accordion's value is a whole number, signal(-1)", .{ open.name, open.zig_type });
    }
    const title = try controls.words(e, j, "title", "Details") orelse return e.x.fail(j.line, "<Accordion> needs title=\"Details\": what the section is called", .{});
    const index = try controls.numberProp(e, j, "index", "0") orelse return e.x.fail(j.line, "<Accordion> needs index={{0}}: which section of the set it is", .{});
    // The widget edits the section's number, `null` for none; the signal
    // holds a number, and -1 is none. Both names are the frame's own, so a
    // local of the app's called `open`, `at` or `sec` is not shadowed.
    const at = try e.tempName("open");
    const which = try e.tempName("at");
    const sec = try e.tempName("sec");
    e.uses_kit = true;
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("var {s}: ?usize = if ({s} < 0) null else @intCast({s});", .{ at, open.read, open.read });
    try e.line("if (kit.accordion(c, {s}, {s}, {s}, &{s})) |{s}| {{", .{ try e.nextId("accordion"), title, index, at, sec });
    e.indent += 1;
    try e.pushScope();
    try e.line("defer {s}.end();", .{sec});
    try emit_jsx_mod.children(e, j.children, .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    try e.line("{s};", .{try open.write(e.x.a, try std.fmt.allocPrint(e.x.a, "if ({s}) |{s}| @intCast({s}) else -1", .{ at, which, which }))});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}
