//! `<Canvas>`: a box an app draws a picture into, and the shapes it draws —
//! `Rect`, `Line`, `Circle` and `Ring`. A painter is a closure, and a TSX view
//! cannot hold one, so a picture here is a *scene*: each child is one call on
//! the canvas, in the order written, which is the order they are painted.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const style = @import("style.zig");
const controls = @import("emit_controls.zig");

const canvas_props = [_][]const u8{ "width", "height" };

/// `<Canvas width={200} height={120}>…</Canvas>`: one leaf the shapes draw in.
pub fn canvas(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &canvas_props, "width and height", "its size is props: give width and height");
    const w = try num(e, j, "width", "200");
    const h = try num(e, j, "height", "120");
    const cv = try e.tempName("cv");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("const {s} = ui.canvas(c, .{{ .width = .{{ .px = {s} }}, .height = .{{ .px = {s} }} }});", .{ cv, w, h });
    // The shapes are drawn into it, so each child knows its name.
    const outer = e.canvas;
    e.canvas = cv;
    try emit_mod.children(e, j.children, .{});
    e.canvas = outer;
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

const emit_mod = @import("emit_jsx.zig");

/// A number, or what to write when it is not there.
fn num(e: *emit.Emit, j: *ast.Jsx, prop: []const u8, sample: []const u8) diag.Error![]const u8 {
    const v = j.prop(prop) orelse return sample;
    return switch (v.kind) {
        .number, .decimal => try emit.expr(e, v),
        else => e.x.fail(v.line, "{s} is a number: {s}={{{s}}}", .{ prop, prop, sample }),
    };
}

/// The colour a shape is drawn in: its own, or the theme's foreground.
fn colour(e: *emit.Emit, j: *ast.Jsx) diag.Error![]const u8 {
    const v = j.prop("color") orelse return "c.theme.foreground";
    const name = switch (v.kind) {
        .string => |s| s,
        else => return e.x.fail(v.line, "a colour's name is a string: color=\"blue-600\"", .{}),
    };
    const lit = style.color(name) orelse return e.x.fail(v.line, "'{s}' is not a colour", .{name});
    return std.fmt.allocPrint(e.x.a, "ui.Color.hex(0x{x:0>6})", .{lit});
}

/// The canvas a shape draws into, or the refusal that it is not in one.
fn into(e: *emit.Emit, j: *ast.Jsx, props: []const []const u8, says: []const u8) diag.Error![]const u8 {
    try controls.unknownProps(e, j, props, says, "it draws no box: put it in a <Canvas>");
    if (j.children.len > 0) return e.x.fail(j.line, "a <{s}> is a shape: it draws itself", .{j.name});
    return e.canvas orelse e.x.fail(j.line, "a <{s}> is drawn in a <Canvas>", .{j.name});
}

const rect_props = [_][]const u8{ "x", "y", "width", "height", "radius", "color" };
/// `<Rect x={8} y={8} width={40} height={24} radius={4} color="blue-600" />`
pub fn rect(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const cv = try into(e, j, &rect_props, "x, y, width, height, radius and color");
    const x = try num(e, j, "x", "0");
    const y = try num(e, j, "y", "0");
    const w = try num(e, j, "width", "10");
    const h = try num(e, j, "height", "10");
    const r = try num(e, j, "radius", "0");
    try e.line("{s}.rect(.{{ .x = {s}, .y = {s}, .w = {s}, .h = {s} }}, {s}, {s});", .{ cv, x, y, w, h, try colour(e, j), r });
}

const line_props = [_][]const u8{ "from", "to", "width", "color" };
/// `<Line from={[8, 8]} to={[80, 40]} width={2} color="gray-300" />`: a
/// straight line between two points.
pub fn line(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const cv = try into(e, j, &line_props, "from, to, width and color");
    const a = try point(e, j, "from");
    const b = try point(e, j, "to");
    const w = try num(e, j, "width", "1");
    try e.line("{s}.line(.{{ .x = {s}, .y = {s} }}, .{{ .x = {s}, .y = {s} }}, .{{ .width = {s}, .color = {s} }});", .{ cv, a[0], a[1], b[0], b[1], w, try colour(e, j) });
}

/// A `[x, y]` prop: a literal pair, written where it is.
fn point(e: *emit.Emit, j: *ast.Jsx, prop: []const u8) diag.Error![2][]const u8 {
    const v = j.prop(prop) orelse return e.x.fail(j.line, "a <Line> needs {s}={{[8, 8]}}", .{prop});
    if (v.kind != .array or v.kind.array.len != 2)
        return e.x.fail(v.line, "{s} is a pair of numbers: {s}={{[8, 8]}}", .{ prop, prop });
    var out: [2][]const u8 = undefined;
    for (v.kind.array, 0..) |item, i| {
        const ex = switch (item) {
            .expr => |ex| ex,
            .spread => return e.x.fail(v.line, "{s} is written out: a spread names no point", .{prop}),
        };
        out[i] = switch (ex.kind) {
            .number, .decimal => try emit.expr(e, ex),
            else => return e.x.fail(ex.line, "{s} is a pair of numbers: {s}={{[8, 8]}}", .{ prop, prop }),
        };
    }
    return out;
}

const circle_props = [_][]const u8{ "x", "y", "radius", "color" };
/// `<Circle x={40} y={24} radius={10} color="green-600" />`
pub fn circle(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const cv = try into(e, j, &circle_props, "x, y, radius and color");
    const x = try num(e, j, "x", "0");
    const y = try num(e, j, "y", "0");
    const r = try num(e, j, "radius", "4");
    try e.line("{s}.circle(.{{ .x = {s}, .y = {s} }}, {s}, {s});", .{ cv, x, y, r, try colour(e, j) });
}

const ring_props = [_][]const u8{ "x", "y", "radius", "width", "color" };
/// `<Ring x={40} y={24} radius={10} width={2} />`: a circle's outline.
pub fn ring(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const cv = try into(e, j, &ring_props, "x, y, radius, width and color");
    const x = try num(e, j, "x", "0");
    const y = try num(e, j, "y", "0");
    const r = try num(e, j, "radius", "4");
    const w = try num(e, j, "width", "1");
    try e.line("{s}.ring(.{{ .x = {s}, .y = {s} }}, {s}, {s}, {s});", .{ cv, x, y, r, w, try colour(e, j) });
}
