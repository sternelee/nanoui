//! `<List>`: a long list of one row height, of which only what is on screen
//! is built — `ui.list`'s cursor, with the row written as an arrow.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const controls = @import("emit_controls.zig");
const emit_jsx_mod = @import("emit_jsx.zig");

const list_props = [_][]const u8{ "count", "rowHeight", "row", "gap", "overscan", "height" };

/// The row an arrow draws: its body as one element, written bare or returned.
pub fn drawRow(e: *emit.Emit, st: *ast.Stmt) diag.Error!void {
    switch (st.kind) {
        .expr => |ex| try emit_jsx_mod.value(e, ex, .{}),
        .return_ => |v| {
            const ex = v orelse return e.x.fail(st.line, "a <List>'s row returns an element: row={{(i) => <Row/>}}", .{});
            try emit_jsx_mod.value(e, ex, .{});
        },
        .block => |stmts| {
            if (stmts.len != 1) return e.x.fail(st.line, "a <List>'s row is one element: row={{(i) => <Row>…</Row>}}", .{});
            try drawRow(e, stmts[0]);
        },
        else => return e.x.fail(st.line, "a <List>'s row is an element: row={{(i) => <Row/>}}", .{}),
    }
}

/// `<List count={tasks().length} rowHeight={28} row={(i) => <Row>…</Row>} />`:
/// a virtualised column. The row is drawn once per index the view holds, and
/// the index is bound to the arrow's parameter.
pub fn list(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &list_props, "count, rowHeight, height, gap, overscan and row", "it is not a box: put the class on the rows it draws");
    if (j.children.len > 0) return e.x.fail(j.line, "a <List> is empty: its rows are the row={{…}} arrow", .{});
    const count = if (j.prop("count")) |v| blk: {
        _ = emit.typeOf(e, v) orelse return e.x.fail(v.line, "a <List>'s count is a number: count={{items().length}}", .{});
        break :blk try emit.expr(e, v);
    } else return e.x.fail(j.line, "a <List> needs count={{items().length}}: how many rows there are", .{});

    const row = j.prop("row") orelse
        return e.x.fail(j.line, "a <List> needs row={{(i) => <Row>…</Row>}}: the row it draws", .{});
    if (row.kind != .arrow) return e.x.fail(row.line, "a <List>'s row is an arrow: row={{(i) => <Row/>}}", .{});
    if (row.kind.arrow.params.len != 1) return e.x.fail(row.line, "a <List>'s row takes the index: row={{(i) => …}}", .{});
    const param = row.kind.arrow.params[0];

    var fields: std.ArrayList([]const u8) = .empty;
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".count = @as(usize, @intCast({s}))", .{count}));
    try controls.numberField(e, j, "rowHeight", "row_height", "28", &fields);
    try controls.numberField(e, j, "gap", "gap", "0", &fields);
    try controls.numberField(e, j, "overscan", "overscan", "4", &fields);
    // A virtualised list has to be told how tall it is unless its parent is.
    if (j.prop("height")) |v| {
        _ = try controls.numberOf(e, v, "height");
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".height = .{{ .px = {s} }}", .{try emit.expr(e, v)}));
    }

    const rows = try e.tempName("rows");
    const at = try e.tempName("at");
    const idx = try e.tempName("idx");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("var {s} = ui.list(c, {s});", .{ rows, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
    try e.line("while ({s}.next()) |{s}| {{", .{ rows, at });
    e.indent += 1;
    try e.pushScope();
    // The index is a `usize` to the list and a number to the arrow.
    try e.line("const {s}: i32 = @intCast({s});", .{ idx, at });
    try e.declare(param, idx, .number);
    try drawRow(e, row.kind.arrow.body);
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    try e.line("{s}.end();", .{rows});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}
