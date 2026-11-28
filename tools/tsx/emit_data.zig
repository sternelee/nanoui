//! DataTable and ColorPicker: rows by column, and a colour out of a palette.
//!
//! A `DataTable` is a record laid out as a table: `rows` is a list of an
//! interface's records, and each column names a field of it, so a column that
//! names a field the record has not is refused while the view is compiled.
//! The header is the same cells as a row — `.grow()`n by the column's weight,
//! so the two line up — with its words dimmed and a line under it.
//!
//! A `ColorPicker` is a row of swatches: the theme's own colours, then a fixed
//! palette of hues. A press writes the colour's `"#rrggbb"` to the signal it is
//! given, which holds a string: the framework has no colour of its own, and a
//! theme colour is only a `ui.Color` at the frame that reads it, so its hex is
//! taken from it there.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const style = @import("style.zig");
const controls = @import("emit_controls.zig");
const emit_jsx_mod = @import("emit_jsx.zig");

/// What a `<DataTable>` takes: the records it draws, the columns over them,
/// and what a press on one reports.
const data_table_props = [_][]const u8{ "rows", "columns", "onRow" };
/// What a `<ColorPicker>` takes: the string signal it writes.
const color_picker_props = [_][]const u8{"value"};

/// The theme's own colours, by field: the first half of a `<ColorPicker>`'s
/// row of swatches.
const theme_colors = [_][]const u8{ "accent", "accent_hover", "text", "muted", "border", "surface", "surface_hover", "background", "danger", "success" };
/// The hues after them, the same whatever the theme is.
const palette = [_]u24{ 0xff3b30, 0xff9500, 0xffcc00, 0x34c759, 0x00c7be, 0x0a84ff, 0x5e5ce6, 0xbf5af2 };

/// One of a `<DataTable>`'s columns: the field of the record it draws, the
/// words over it, and the share of the row's width it takes (1 where the
/// column does not say).
const Column = struct { key: []const u8, label: []const u8, width: ?[]const u8 = null };

/// `<DataTable rows={tasks()} columns={[{ key: "title", label: "Task", width: 2 }]}
/// onRow={(i) => …} />`: the records as rows, whose cells are the fields its
/// columns name.
pub fn dataTable(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &data_table_props, "rows, columns and onRow", "it lays out the records it is given: say rows={tasks()} instead", "a <{s}> is empty: it draws its own rows");
    // The records: a list of one interface's, declared here or imported.
    const rows_expr = j.prop("rows") orelse
        return e.x.fail(j.line, "a <DataTable> needs rows={{tasks()}}: the records it draws", .{});
    const rows_ty = emit.typeOf(e, rows_expr) orelse
        return e.x.fail(rows_expr.line, "a <DataTable>'s rows are a list of records: rows={{tasks()}}", .{});
    const record = rows_ty.elem() orelse
        return e.x.fail(rows_expr.line, "a <DataTable>'s rows are a list of records, not a {s}: rows={{tasks()}}", .{controls.typeName(rows_ty)});
    const iface = switch (record) {
        .name => |n| e.types.find(n) orelse
            return e.x.fail(rows_expr.line, "a <DataTable>'s rows are a list of records: '{s}' is no interface of this file", .{n}),
        else => return e.x.fail(rows_expr.line, "a <DataTable>'s rows are a list of records, not a list of {s}: rows={{tasks()}}", .{controls.typeName(record)}),
    };
    const cols = try columns(e, j, iface);
    if (j.has("onRow") and j.prop("onRow") == null) {
        return e.x.fail(j.line, "a <DataTable>'s onRow is a function: onRow={{(i) => …}}", .{});
    }
    const press = j.prop("onRow");
    const rows = try emit.expr(e, rows_expr);
    const row = try e.tempName("row");
    const at: ?[]const u8 = if (press != null) try e.tempName("at") else null;

    const table = try e.tempName("d");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    // The table's box, and its roles: a list of rows, as a `<Table>` is.
    try e.line("const {s} = ui.div(c).column().wFull().border(c.theme.border).rounded(8).clip();", .{table});
    try e.line("defer {s}.end();", .{table});
    try e.line("ui.access.describe(c, {s}.index, .{{ .role = .list }});", .{table});
    // The heading: the columns' words, dimmed, over a line.
    try e.line("{{", .{});
    e.indent += 1;
    const head = try e.tempName("d");
    try e.line("const {s} = ui.div(c).column();", .{head});
    try e.line("defer {s}.end();", .{head});
    const head_line = try e.tempName("d");
    try e.line("const {s} = ui.div(c).row().wFull().itemsCenter().px(3).py(2).gap(3);", .{head_line});
    try e.line("defer {s}.end();", .{head_line});
    try e.line("ui.access.describe(c, {s}.index, .{{ .role = .row, .header = true }});", .{head_line});
    try cells(e, cols, null);
    // A line under the heading, inside its own box, as a row's has.
    try e.line("ui.divider(c);", .{});
    e.indent -= 1;
    try e.line("}}", .{});
    // A row per record: the same cells, each drawing the field its column
    // names. A press on one reports its place in the list.
    if (at) |ix| {
        try e.line("for ({s}, 0..) |{s}, {s}| {{", .{ rows, row, ix });
    } else try e.line("for ({s}) |{s}| {{", .{ rows, row });
    e.indent += 1;
    try e.pushScope();
    try e.declare(row, row, record);
    try e.line("{{", .{});
    e.indent += 1;
    const box = try e.tempName("d");
    try e.line("const {s} = ui.div(c).column();", .{box});
    try e.line("defer {s}.end();", .{box});
    const line = try e.tempName("d");
    // A row that reports its press is a control, and lights under the pointer.
    if (press != null) {
        try e.line("const {s} = ui.div(c).row().wFull().itemsCenter().px(3).py(2).gap(3).control().hover(c.theme.surface_hover);", .{line});
    } else try e.line("const {s} = ui.div(c).row().wFull().itemsCenter().px(3).py(2).gap(3);", .{line});
    try e.line("defer {s}.end();", .{line});
    try e.line("ui.access.describe(c, {s}.index, .{{ .role = .row }});", .{line});
    try cells(e, cols, row);
    if (press) |h| {
        try e.line("if ({s}.clicked()) {{", .{line});
        e.indent += 1;
        try e.pushScope();
        // The index a press reports is the record's place in the whole list,
        // read as the number a signal holds; a handler that ignores it does
        // not make Zig refuse the capture it never reads.
        const wrote = e.out.items.len;
        try emit.handlerWith(e, h, .{ .text = try std.fmt.allocPrint(e.x.a, "@as(i32, @intCast({s}))", .{at.?}), .ty = .number });
        if (std.mem.indexOf(u8, e.out.items[wrote..], at.?) == null) try e.line("_ = {s};", .{at.?});
        e.popScope();
        e.indent -= 1;
        try e.line("}}", .{});
    }
    e.indent -= 1;
    try e.line("}}", .{});
    try e.line("ui.divider(c);", .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// The columns a `<DataTable>` names: an array of object literals, each with
/// the field it draws, the words over it, and its share of the width. Refused
/// by name: a column that is not an object, one without `key` or `label`, a
/// `key` the record has no field of, and a field a column has not.
fn columns(e: *emit.Emit, j: *ast.Jsx, iface: *const ast.Interface) diag.Error![]const Column {
    const says = "a <DataTable>'s columns are written out: columns={[{ key: \"title\", label: \"Task\" }]}";
    const v = j.prop("columns") orelse
        return e.x.fail(j.line, "a <DataTable> needs columns={{[…]}}: the columns it draws", .{});
    const items = switch (v.kind) {
        .array => |list| list,
        else => return e.x.fail(v.line, "{s}", .{says}),
    };
    if (items.len == 0) return e.x.fail(v.line, "a <DataTable> needs at least one column", .{});
    var out: std.ArrayList(Column) = .empty;
    for (items) |item| {
        const ex = switch (item) {
            .expr => |x| x,
            .spread => return e.x.fail(v.line, "{s}", .{says}),
        };
        if (ex.kind != .object) return e.x.fail(ex.line, "{s}", .{says});
        if (ex.kind.object.spread != null) return e.x.fail(ex.line, "a column is written out: no spread in one", .{});
        var col: Column = .{ .key = "", .label = "" };
        var key_at: u32 = ex.line;
        for (ex.kind.object.fields) |f| {
            if (emit.eq(f.name, "key")) {
                col.key = switch (f.value.kind) {
                    .string => |s| s,
                    else => return e.x.fail(f.value.line, "a column's key is the name of a field of {s}: key: \"title\"", .{iface.name}),
                };
                key_at = f.value.line;
            } else if (emit.eq(f.name, "label")) {
                col.label = switch (f.value.kind) {
                    .string => |s| s,
                    else => return e.x.fail(f.value.line, "a column's label is the words over its cells: label: \"Task\"", .{}),
                };
            } else if (emit.eq(f.name, "width")) {
                switch (f.value.kind) {
                    .number, .decimal => col.width = try emit.expr(e, f.value),
                    else => return e.x.fail(f.value.line, "a column's width is a number: the share of the row it takes, width: 2", .{}),
                }
            } else return e.x.fail(f.line, "'{s}' is not a column's field: key, label or width", .{f.name});
        }
        if (col.key.len == 0) return e.x.fail(ex.line, "a column needs key: the field of {s} its cells draw", .{iface.name});
        if (col.label.len == 0) return e.x.fail(ex.line, "a column needs label: the words over its cells", .{});
        // The field is checked here, while the view is compiled: a name the
        // record has not is a typo, not a cell that draws nothing.
        if (e.types.field(iface.name, col.key) == null) {
            return e.x.fail(key_at, "'{s}' is not a field of {s}: a column's key names one", .{ col.key, iface.name });
        }
        try out.append(e.x.a, col);
    }
    return out.items;
}

/// The cells of a row: one box per column, drawing the field it names — or,
/// with no `row`, the column's label, dimmed and medium, for the heading. Each
/// takes its column's share of the row, so the two line up.
fn cells(e: *emit.Emit, cols: []const Column, row: ?[]const u8) diag.Error!void {
    const head: style.TextBits = .{ .weight = ".medium", .theme_color = "c.theme.muted" };
    for (cols) |col| {
        const text = if (row) |r|
            try std.fmt.allocPrint(e.x.a, "{s}.{s}", .{ r, col.key })
        else
            try emit.quote(e.x.a, col.label);
        const box = try e.tempName("d");
        try e.line("{{", .{});
        e.indent += 1;
        try e.line("const {s} = ui.div(c).grow();", .{box});
        // A column's width is the share it grows by, not a width in points:
        // the header and every row grow alike, and line up.
        if (col.width) |w| try e.line("c.node({s}.index).style.grow = {s};", .{ box, w });
        try e.line("defer {s}.end();", .{box});
        try e.line("ui.access.describe(c, {s}.index, .{{ .role = .group }});", .{box});
        try e.line("ui.text(c, tsxStr(c, {s}), {s});", .{ text, try emit_jsx_mod.textOpts(e, if (row == null) head else .{}) });
        e.indent -= 1;
        try e.line("}}", .{});
    }
}

/// `<ColorPicker value={tint()} />`: the theme's colours and a fixed palette as
/// swatches in a row, the one the signal holds ringed; a press writes its hex.
pub fn colorPicker(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &color_picker_props, "value", "it draws its own swatches: say value={tint()} instead", "a <{s}> is empty: it draws its own swatches");
    // The signal holds a string: `"#rrggbb"`. A colour of its own there is not.
    const s = try controls.boundSignal(e, j, "value", .string);
    const read = try emit.signalRead(e.x.a, s);
    const row = try e.tempName("d");
    const sw = try e.tempName("sw");
    const ring = try e.tempName("ring");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    // A theme colour is a `ui.Color` only here, in the frame: its hex is taken
    // from the colour itself, so the swatch writes what it shows.
    try e.line("const Hex = struct {{", .{});
    e.indent += 1;
    // `f`, not `c`: a name the view's own function takes is not one a
    // declaration inside it may take again.
    try e.line("fn of(f: *ui.Context, col: ui.Color) []const u8 {{", .{});
    e.indent += 1;
    try e.line("return f.print(\"#{{x:0>2}}{{x:0>2}}{{x:0>2}}\", .{{ byte(col.r), byte(col.g), byte(col.b) }});", .{});
    e.indent -= 1;
    try e.line("}}", .{});
    try e.line("fn byte(v: f32) u8 {{", .{});
    e.indent += 1;
    try e.line("return @as(u8, @intFromFloat(@round(@min(@max(v, 0), 1) * 255)));", .{});
    e.indent -= 1;
    try e.line("}}", .{});
    e.indent -= 1;
    try e.line("}};", .{});
    // The swatches, in the order they are drawn.
    try e.line("const swatches = [_]struct {{ col: ui.Color, hex: []const u8 }}{{", .{});
    e.indent += 1;
    for (theme_colors) |field| {
        try e.line(".{{ .col = c.theme.{s}, .hex = Hex.of(c, c.theme.{s}) }},", .{ field, field });
    }
    for (palette) |hue| {
        try e.line(".{{ .col = ui.Color.hex(0x{x:0>6}), .hex = \"#{x:0>6}\" }},", .{ hue, hue });
    }
    e.indent -= 1;
    try e.line("}};", .{});
    try e.line("const {s} = ui.div(c).row().gap(6).itemsCenter();", .{row});
    try e.line("defer {s}.end();", .{row});
    try e.line("for (swatches) |{s}| {{", .{sw});
    e.indent += 1;
    try e.pushScope();
    // The one the value holds is ringed, and reads as chosen.
    try e.line("const {s} = std.mem.eql(u8, {s}, {s}.hex);", .{ ring, read, sw });
    const it = try e.tempName("d");
    try e.line("var {s} = ui.div(c).size(18, 18).rounded(5).bg({s}.col).control();", .{ it, sw });
    try e.line("if ({s}) {s} = {s}.border(c.theme.text).borderW(2);", .{ ring, it, it });
    try e.line("defer {s}.end();", .{it});
    try e.line("ui.access.describe(c, {s}.index, .{{ .role = .button, .label = {s}.hex, .selected = {s} }});", .{ it, sw, ring });
    try e.line("if ({s}.clicked()) {s};", .{ it, try emit.signalWrite(e.x.a, s, try std.fmt.allocPrint(e.x.a, "{s}.hex", .{sw})) });
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

const plot_props = [_][]const u8{ "values", "kind", "height", "min", "max", "grid", "labels" };
const plot_kinds = [_][]const u8{ "line", "area", "bars", "dot" };

/// `<Plot values={[0.2, 0.7, 0.4]} kind="line" height={120} />`: a chart of
/// the numbers it is given, written out where they are — a signal's list of
/// numbers is not a type the compiler has yet.
pub fn plot(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &plot_props, "values, kind, height, min, max, grid and labels", "say height={120} instead", "a <{s}> is empty: it draws the series it is given");
    const values = j.prop("values") orelse
        return e.x.fail(j.line, "a <Plot> needs values={{[0.2, 0.7, 0.4]}}: the numbers it draws", .{});
    if (values.kind != .array or values.kind.array.len == 0)
        return e.x.fail(values.line, "a <Plot>'s values are an array of numbers: values={{[0.2, 0.7]}}", .{});
    var list: std.ArrayList(u8) = .empty;
    for (values.kind.array, 0..) |item, i| {
        const ex = switch (item) {
            .expr => |ex| ex,
            .spread => return e.x.fail(values.line, "a <Plot>'s values are written out: a spread names none", .{}),
        };
        switch (ex.kind) {
            .number, .decimal => {},
            else => return e.x.fail(ex.line, "a <Plot>'s values are numbers: values={{[0.2, 0.7]}}", .{}),
        }
        if (i > 0) try list.appendSlice(e.x.a, ", ");
        try list.appendSlice(e.x.a, try emit.expr(e, ex));
    }
    var series: std.ArrayList([]const u8) = .empty;
    try series.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".values = &.{{ {s} }}", .{list.items}));
    if (j.prop("kind")) |v| {
        const at = try controls.nameOf(e, v, "kind", &plot_kinds, "line, area, bars or dot");
        try series.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".kind = .{s}", .{at}));
    }
    var fields: std.ArrayList([]const u8) = .empty;
    try controls.numberField(e, j, "height", "height", "120", &fields);
    try controls.numberField(e, j, "min", "min", "0", &fields);
    try controls.numberField(e, j, "max", "max", "1", &fields);
    try controls.numberField(e, j, "grid", "grid", "4", &fields);
    // The two numbers are on unless the app says otherwise.
    if (j.prop("labels")) |v| switch (v.kind) {
        .boolean => |b| if (!b) try fields.append(e.x.a, ".labels = false"),
        else => return e.x.fail(v.line, "labels is a flag: labels={{false}}", .{}),
    };
    e.uses_kit = true;
    const one = try emit_jsx_mod.structLiteral(e.x.a, series.items);
    try e.line("kit.plot(c, &.{{ {s} }}, {s});", .{ one, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
}

const diff_props = [_][]const u8{ "old", "new", "height", "numbers", "split" };

/// `<DiffView old={before()} new={after()} height={240} />`: the lines between
/// two texts, a removed one tinted red and an added one green. Unified only:
/// `split` is refused, nanoui draws one column.
pub fn diffView(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &diff_props, "old, new, height and numbers", "say height={240} instead", "a <{s}> is empty: it draws the lines between the two texts");
    if (j.prop("split")) |v| return e.x.fail(v.line, "a <DiffView> is one column: split={{true}} is not drawn yet", .{});
    const before = try stringText(e, j, "old", "the text before");
    const after = try stringText(e, j, "new", "the text after");
    var fields: std.ArrayList([]const u8) = .empty;
    if (j.prop("height")) |v| {
        _ = try controls.numberOf(e, v, "height");
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".height = .{{ .px = {s} }}", .{try emit.expr(e, v)}));
    }
    if (j.prop("numbers")) |v| switch (v.kind) {
        .boolean => |b| if (!b) try fields.append(e.x.a, ".numbers = false"),
        else => return e.x.fail(v.line, "numbers is a flag: numbers={{false}}", .{}),
    };
    e.uses_kit = true;
    const rows = try e.tempName("rows");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    // The rows are the frame's, like any list a widget builds for itself.
    try e.line("const {s} = kit.diff.lines(c.alloc(), {s}, {s}) catch &.{{}};", .{ rows, before, after });
    try e.line("kit.diff.view(c, {s}, {s});", .{ rows, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// A prop that is text: a string literal, a signal read, or any expression
/// that is a string.
fn stringText(e: *emit.Emit, j: *ast.Jsx, prop: []const u8, what: []const u8) diag.Error![]const u8 {
    const v = j.prop(prop) orelse
        return e.x.fail(j.line, "a <DiffView> needs {s}={{{s}()}}: {s}", .{ prop, prop, what });
    const ty = emit.typeOf(e, v) orelse
        return e.x.fail(v.line, "{s} is text: {s}=\"…\"", .{ prop, prop });
    if (ty != .string) return e.x.fail(v.line, "{s} is text, not a {s}", .{ prop, controls.typeName(ty) });
    return emit.expr(e, v);
}
