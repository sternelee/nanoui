//! Who a screen shows: `Avatar`, a person's picture or their initials, and
//! `AvatarGroup`, those people overlapping. Neither takes input: each is a
//! `kit` call, draws itself, and takes its size and ring as props rather than
//! a class. An `Avatar`'s picture is embedded like an `<Image>`'s, and its
//! `name` is also the name the picture is cached under.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const style = @import("style.zig");
const controls = @import("emit_controls.zig");
const image_emit = @import("emit_image.zig");
const emit_jsx_mod = @import("emit_jsx.zig");
const pickers = @import("emit_pickers.zig");

const avatar_props = [_][]const u8{ "name", "src", "size", "ring" };
const group_props = [_][]const u8{ "names", "size", "max" };

/// An `AvatarGroup`'s people are `names`, not `options`.
const names_wording = pickers.Wording{
    .not_array = "a <{s}>'s names are an array of strings: names={{[\"Ada\", \"Bob\"]}}",
    .empty = "a <{s}> needs at least one name",
    .spread = "a <{s}>'s names are written out: a spread names no one",
    .not_item = "a <{s}>'s names are strings",
    .missing = "<{s}> needs names={{[\"a\", \"b\"]}}",
};

/// `<Avatar name="Ada" size={28} ring="blue-600" />`: one person, in a circle
/// of their own colour, or their picture in it.
pub fn avatar(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &avatar_props, "name, src, size and ring", "say size={28} instead", "a <{s}> is empty: it draws the person");
    var fields: std.ArrayList([]const u8) = .empty;
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".name = {s}", .{try name(e, j, "name")}));
    if (j.prop("src")) |v| {
        // The bytes are the const a picture is, and the name is what the
        // image cache holds them under (`kit.avatar` keys on `opts.name`).
        const src = try image_emit.literal(e, v);
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".image = {s}", .{try e.assets.constOf(e, src.text, src.line)}));
    }
    try controls.numField(e, j, "size", "size", &fields);
    if (j.prop("ring")) |v| {
        const ring = switch (v.kind) {
            .string => |s| s,
            else => return e.x.fail(v.line, "a ring is a colour's name: ring=\"blue-600\"", .{}),
        };
        const lit = style.color(ring) orelse return e.x.fail(v.line, "'{s}' is not a colour", .{ring});
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".ring = ui.Color.hex(0x{x:0>6})", .{lit}));
    }
    e.uses_kit = true;
    try e.line("_ = kit.avatar(c, {s});", .{try emit_jsx_mod.structLiteral(e.x.a, fields.items)});
}

/// `<AvatarGroup names={["Ada", "Bob", "Cy"]} size={24} max={3} />`: the
/// people in a row, overlapping, and "+n" for those past `max`.
pub fn avatarGroup(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &group_props, "names, size and max", "say size={24} instead", "a <{s}> is empty: it draws the people");
    const list = try pickers.named(e, j, "names", names_wording);
    var fields: std.ArrayList([]const u8) = .empty;
    try controls.numField(e, j, "size", "size", &fields);
    try controls.numField(e, j, "max", "max", &fields);
    e.uses_kit = true;
    try e.line("kit.avatarGroup(c, &.{{ {s} }}, {s});", .{ list, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
}

/// `name="Ada"`, or `name={t.owner}`: a string literal, or a string the frame
/// holds — the owner of the row this avatar is in.
fn name(e: *emit.Emit, j: *ast.Jsx, prop: []const u8) diag.Error![]const u8 {
    const v = j.prop(prop) orelse return e.x.fail(j.line, "<{s}> needs {s}=\"Ada\": who it shows", .{ j.name, prop });
    if (v.kind == .string) return emit.expr(e, v);
    if (emit.typeOf(e, v)) |ty| if (ty == .string) return emit.expr(e, v);
    return e.x.fail(v.line, "<{s}>'s {s} is a string: {s}=\"Ada\", or {s}={{t.owner}}", .{ j.name, prop, prop, prop });
}
