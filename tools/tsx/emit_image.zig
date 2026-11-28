//! Pictures: `<Image src="./logo.png" />` and `<Svg src="./mark.svg" />`.
//! The bytes are embedded when the app is built (`@embedFile`), one const per
//! distinct src, written once near the top of the file: a picture is part of
//! the binary, so nothing is opened at run time.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const style = @import("style.zig");
const emit_jsx_mod = @import("emit_jsx.zig");

/// Where a `src` is looked for: the .tsx's directory as this machine sees it,
/// and how that directory is written from the output file's (`""` when the
/// two are the same).
pub const Where = struct {
    prefix: []const u8 = "",
    /// This unit is a set of components another file calls: no `State` of its
    /// own, and every component generic over the caller's.
    parts: bool = false,
    /// The .tsx's directory, to check a picture is there; null when the
    /// compiler was given a name without a directory (a test's string).
    dir: ?[]const u8 = null,
    io: ?std.Io = null,
};

/// One picture: its `src` as the author wrote it, and the const its bytes are in.
pub const Asset = struct { src: []const u8, name: []const u8 };

/// The pictures a file embeds, in the order they are first written.
pub const Table = struct {
    list: std.ArrayList(Asset) = .empty,
    where: Where = .{},

    /// The const that holds `src`'s bytes, added to the table if this is the
    /// first picture of that name.
    pub fn constOf(t: *Table, e: *emit.Emit, src: []const u8, line: u32) diag.Error![]const u8 {
        for (t.list.items) |a| if (std.mem.eql(u8, a.src, src)) return a.name;
        try t.there(e, src, line);
        const name = try std.fmt.allocPrint(e.x.a, "tsx_asset_{d}", .{t.list.items.len});
        try t.list.append(e.x.a, .{ .src = src, .name = name });
        return name;
    }

    /// A src the compiler can't see is an error at its own line, when the
    /// file it is written in is known.
    fn there(t: *Table, e: *emit.Emit, src: []const u8, line: u32) diag.Error!void {
        const dir = t.where.dir orelse return;
        const io = t.where.io orelse return;
        const path = try std.fs.path.join(e.x.a, &.{ dir, src });
        std.Io.Dir.cwd().access(io, path, .{}) catch |err| {
            return e.x.fail(line, "'{s}' can't be read: {s} (relative to {s})", .{ src, @errorName(err), dir });
        };
    }

    /// The `@embedFile` consts, as the file writes them after its imports.
    pub fn consts(t: *Table, e: *emit.Emit) diag.Error![]const u8 {
        if (t.list.items.len == 0) return "";
        var out: std.ArrayList(u8) = .empty;
        for (t.list.items) |a| {
            // Written where the generated file is: a `./` in the src is this
            // file's own directory, which the prefix already names.
            const rest = if (std.mem.startsWith(u8, a.src, "./")) a.src[2..] else a.src;
            const path = if (t.where.prefix.len == 0) a.src else try std.fmt.allocPrint(e.x.a, "{s}{s}", .{ t.where.prefix, rest });
            const line = try std.fmt.allocPrint(e.x.a, "/// `{s}`, embedded at build time.\nconst {s} = @embedFile({s});\n", .{ a.src, a.name, try emit.quote(e.x.a, path) });
            try out.appendSlice(e.x.a, line);
        }
        try out.append(e.x.a, '\n');
        return out.items;
    }
};

const image_props = [_][]const u8{ "src", "width", "height", "maxWidth", "maxHeight", "radius", "opacity", "scale" };
const svg_props = [_][]const u8{ "src", "size", "width", "height", "color" };

/// `<Image src="./logo.png" width={120} height={120} radius={12} />`: a
/// picture at its own size, or in a box of its own.
pub fn image(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const src = try source(e, j);
    try picture(e, j);
    try noClass(e, j);
    try only(e, j, &image_props, "src, width, height, maxWidth, maxHeight, radius, opacity and scale");
    var fields: std.ArrayList([]const u8) = .empty;
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".key = {s}", .{try emit.quote(e.x.a, src.text)}));
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".bytes = {s}", .{try e.assets.constOf(e, src.text, src.line)}));
    const w = j.prop("width");
    const h = j.prop("height");
    if (w != null and h != null) {
        const box = try std.fmt.allocPrint(e.x.a, ".box = .{{ .w = {s}, .h = {s} }}", .{ try number(e, w.?, "width"), try number(e, h.?, "height") });
        try fields.append(e.x.a, box);
    } else if (w != null or h != null) {
        return e.x.fail((w orelse h).?.line, "an <Image>'s width and height go together, or it keeps its own size", .{});
    }
    try numberField(e, j, "maxWidth", "max_width", &fields);
    try numberField(e, j, "maxHeight", "max_height", &fields);
    try numberField(e, j, "radius", "radius", &fields);
    try numberField(e, j, "opacity", "opacity", &fields);
    try numberField(e, j, "scale", "scale", &fields);
    try e.line("_ = ui.image(c, {s});", .{try emit_jsx_mod.structLiteral(e.x.a, fields.items)});
}

/// `<Svg src="./mark.svg" size={16} color="blue-600" />`: a document drawn at
/// the screen's pixel density, its shape in one colour.
pub fn svg(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const src = try source(e, j);
    try picture(e, j);
    try only(e, j, &svg_props, "src, size, width, height and color");
    var fields: std.ArrayList([]const u8) = .empty;
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".key = {s}", .{try emit.quote(e.x.a, src.text)}));
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".bytes = {s}", .{try e.assets.constOf(e, src.text, src.line)}));
    try numberField(e, j, "size", "size", &fields);
    try numberField(e, j, "width", "width", &fields);
    try numberField(e, j, "height", "height", &fields);
    if (j.prop("color")) |v| {
        const name = switch (v.kind) {
            .string => |s| s,
            else => return e.x.fail(v.line, "a colour's name is a string: color=\"blue-600\"", .{}),
        };
        const lit = style.color(name) orelse return e.x.fail(v.line, "'{s}' is not a colour", .{name});
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".color = ui.Color.hex(0x{x:0>6})", .{lit}));
    }
    try e.line("_ = ui.svg(c, {s});", .{try emit_jsx_mod.structLiteral(e.x.a, fields.items)});
}

const Source = struct { text: []const u8, line: u32 };

fn source(e: *emit.Emit, j: *ast.Jsx) diag.Error!Source {
    const v = j.prop("src") orelse return e.x.fail(j.line, "<{s}> needs src=\"./picture.png\": the file it shows", .{j.name});
    return literal(e, v);
}

/// A `src` that is there: a string literal, relative to the .tsx file it is
/// written in. An `Avatar`'s picture is optional, so it reads its own prop
/// and comes here with the value.
pub fn literal(e: *emit.Emit, v: *ast.Expr) diag.Error!Source {
    const text = switch (v.kind) {
        .string => |s| s,
        else => return e.x.fail(v.line, "'src' is a string literal: a picture is embedded when the app is built", .{}),
    };
    if (std.mem.startsWith(u8, text, "/") or std.fs.path.isAbsolute(text)) return e.x.fail(v.line, "a src is relative to the .tsx file", .{});
    return .{ .text = text, .line = v.line };
}

/// A picture has nothing in it: it draws its file.
fn picture(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    if (j.children.len == 0) return;
    return e.x.fail(j.line, "an <{s}> is empty: it draws its picture", .{j.name});
}

/// A picture is not a box: no classes, its size and shape in props of its own.
fn noClass(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    for (j.props) |p| {
        if (!emit.eq(p.name, "class") and !emit.eq(p.name, "className")) continue;
        return e.x.fail(p.line, "'{s}' on an <Image>: a picture has no box here, so say radius={{12}} or opacity={{0.8}}", .{p.name});
    }
}

/// The props this element has, so a typo is refused instead of dropped.
fn only(e: *emit.Emit, j: *ast.Jsx, props: []const []const u8, says: []const u8) diag.Error!void {
    for (j.props) |p| {
        if (emit.eq(p.name, "key")) continue;
        var known = false;
        for (props) |k| if (emit.eq(k, p.name)) {
            known = true;
        };
        if (!known) return e.x.fail(p.line, "<{s}> takes {s}", .{ j.name, says });
    }
}

/// A prop whose value is a number, as Zig writes it.
fn number(e: *emit.Emit, v: *ast.Expr, what: []const u8) diag.Error![]const u8 {
    switch (v.kind) {
        .number, .decimal => {},
        else => return e.x.fail(v.line, "{s} is a number here", .{what}),
    }
    return emit.expr(e, v);
}

fn numberField(e: *emit.Emit, j: *ast.Jsx, name: []const u8, zig_name: []const u8, fields: *std.ArrayList([]const u8)) diag.Error!void {
    const v = j.prop(name) orelse return;
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".{s} = {s}", .{ zig_name, try number(e, v, name) }));
}
