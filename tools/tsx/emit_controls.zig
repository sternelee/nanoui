//! The widgets a view puts in a row: a progress bar, a badge, an icon, and
//! the controls that edit the signal they are bound to.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const emit_jsx_mod = @import("emit_jsx.zig");
const pickers = @import("emit_pickers.zig");

const progress_props = [_][]const u8{ "value", "status", "height", "width" };
const progress_statuses = [_][]const u8{ "neutral", "info", "success", "warning", "danger" };

/// `<Progress value={0.4} />`, or `<Progress />` for a task under way: `kit`
/// draws both, the second sweeping until a value is given. `status` colours
/// it, `height` sizes the bar and `width` its room.
pub fn progress(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try unknownProps(e, j, &progress_props, "value, status, height and width", "say width={200} instead");
    if (j.children.len > 0) return e.x.fail(j.line, "a <Progress> is empty: it draws the bar", .{});
    var fields: std.ArrayList([]const u8) = .empty;
    // How far along, from 0 to 1; nothing at all is the bar under way.
    const value = if (j.prop("value")) |v| blk: {
        _ = emit.typeOf(e, v) orelse return e.x.fail(v.line, "value is how far along: value={{0.4}}", .{});
        // A signal's own Zig type says whether it is already a float; an `i32`
        // (`0.4` is not one) is turned into one here.
        const zig: []const u8 = switch (v.kind) {
            .decimal => "f32",
            .call => if (v.kind.call.callee.kind == .ident) (e.signal(v.kind.call.callee.kind.ident) orelse return e.x.fail(v.line, "value is how far along: value={{0.4}}", .{})).zig_type else "",
            else => "",
        };
        const text = try emit.expr(e, v);
        break :blk if (zig.len > 0 and zig[0] == 'f')
            try std.fmt.allocPrint(e.x.a, "@as(f32, {s})", .{text})
        else
            try std.fmt.allocPrint(e.x.a, "@as(f32, @floatFromInt({s}))", .{text});
    } else "null";
    if (j.prop("status")) |v| {
        const at = try nameOf(e, v, "status", &progress_statuses, "neutral, info, success, warning or danger");
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".status = .{s}", .{at}));
    }
    try numberField(e, j, "height", "height", "6", &fields);
    if (j.prop("width")) |v| {
        _ = try numberOf(e, v, "width");
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".width = .{{ .px = {s} }}", .{try emit.expr(e, v)}));
    }
    e.uses_kit = true;
    try e.line("kit.progress(c, {s}, {s});", .{ value, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
}

pub fn icon(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const name = j.prop("name") orelse return e.x.fail(j.line, "<Icon> needs name=\"star\"", .{});
    const symbol = switch (name.kind) {
        .string => |s| s,
        else => return e.x.fail(name.line, "an icon's name is a string", .{}),
    };
    var fields: std.ArrayList([]const u8) = .empty;
    if (j.prop("size")) |v| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".size = {s}", .{try emit.expr(e, v)}));
    try e.line("ui.icon(c, {s}, {s});", .{ try emit.quote(e.x.a, symbol), try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
}

pub fn numberOf(e: *emit.Emit, v: *ast.Expr, what: []const u8) diag.Error!f32 {
    return switch (v.kind) {
        .number, .decimal => |n| @floatCast(n),
        else => e.x.fail(v.line, "{s} is a number here", .{what}),
    };
}

/// `value={name()}`: the signal a widget edits, which it takes a pointer
/// to. `want` is the type the widget needs.
pub fn boundSignal(e: *emit.Emit, j: *ast.Jsx, prop: []const u8, want: ?ast.Type) diag.Error!*emit.Signal {
    const v = j.prop(prop) orelse return e.x.fail(j.line, "<{s}> needs {s}={{signal()}}: the signal it edits", .{ j.name, prop });
    if (v.kind != .call or v.kind.call.callee.kind != .ident or v.kind.call.args.len != 0) {
        return e.x.fail(v.line, "<{s}>'s {s} is the signal it edits: {s}={{name()}}", .{ j.name, prop, prop });
    }
    const name = v.kind.call.callee.kind.ident;
    const s = e.signal(name) orelse return e.x.fail(v.line, "'{s}' is not a signal: <{s}>'s {s} is a signal it edits", .{ name, j.name, prop });
    if (want) |w| if (!s.ty.eql(w)) return e.x.fail(v.line, "'{s}' holds a {s}: <{s}>'s {s} is a {s}", .{ name, typeName(s.ty), j.name, prop, typeName(w) });
    return s;
}

/// The signal an element opens and closes by — `open={show()}`, or an
/// `Accordion`'s `value={open_section()}` — as the pointer the widget takes,
/// and as this frame reads and writes it. A `useState` local is a pointer
/// already, so it is handed over as it is.
pub const Pointer = struct {
    /// The name the TSX wrote: `show`.
    name: []const u8,
    /// Its value now: `s.show`, or `show.*`.
    read: []const u8,
    /// What the widget is given: `&s.show`, or the local itself.
    at: []const u8,
    ty: ast.Type,
    zig_type: []const u8,
    /// The state field it is, while it is one.
    signal: ?*emit.Signal = null,

    /// A new value written from here: `s.show = x`, or `show.* = x`.
    pub fn write(p: Pointer, a: std.mem.Allocator, value: []const u8) diag.Error![]const u8 {
        if (p.signal) |s| return emit.signalWrite(a, s, value);
        return std.fmt.allocPrint(a, "{s}.* = {s}", .{ p.name, value });
    }
};

pub fn boundPointer(e: *emit.Emit, j: *ast.Jsx, prop: []const u8, want: ?ast.Type) diag.Error!Pointer {
    const v = j.prop(prop) orelse return e.x.fail(j.line, "<{s}> needs {s}={{name()}}: the signal that shows it", .{ j.name, prop });
    if (v.kind != .call or v.kind.call.callee.kind != .ident or v.kind.call.args.len != 0) {
        return e.x.fail(v.line, "<{s}>'s {s} is the signal that shows it: {s}={{name()}}", .{ j.name, prop, prop });
    }
    const name = v.kind.call.callee.kind.ident;
    if (e.signal(name)) |s| {
        if (want) |w| if (!s.ty.eql(w)) return e.x.fail(v.line, "'{s}' holds a {s}: <{s}>'s {s} is a {s}", .{ name, typeName(s.ty), j.name, prop, typeName(w) });
        return .{ .name = s.name, .read = try emit.signalRead(e.x.a, s), .at = try std.fmt.allocPrint(e.x.a, "&s.{s}", .{s.name}), .ty = s.ty, .zig_type = s.zig_type, .signal = s };
    }
    if (e.local_state.get(name)) |ls| {
        if (want) |w| if (!ls.ty.eql(w)) return e.x.fail(v.line, "'{s}' holds a {s}: <{s}>'s {s} is a {s}", .{ name, typeName(ls.ty), j.name, prop, typeName(w) });
        return .{ .name = name, .read = try std.fmt.allocPrint(e.x.a, "{s}.*", .{name}), .at = name, .ty = ls.ty, .zig_type = ls.zig_type };
    }
    return e.x.fail(v.line, "'{s}' is not a signal: <{s}>'s {s} is a signal or a local of useState", .{ name, j.name, prop });
}

pub fn typeName(ty: ast.Type) []const u8 {
    return switch (ty) {
        .number => "number",
        .string => "string",
        .boolean => "boolean",
        .name => |n| n,
        .array => "list",
        .callback => "callback",
        .callback_of => "callback",
        .children => "children",
    };
}

pub fn stringProp(e: *emit.Emit, v: *ast.Expr, what: []const u8) diag.Error![]const u8 {
    return switch (v.kind) {
        .string => |s| emit.quote(e.x.a, s),
        else => e.x.fail(v.line, "{s} is a string literal", .{what}),
    };
}

/// A prop that is `true` alone (`password`) or an expression (`password={x}`).
pub fn boolField(e: *emit.Emit, j: *ast.Jsx, name: []const u8, zig_name: []const u8, fields: *std.ArrayList([]const u8)) diag.Error!void {
    if (!j.has(name)) return;
    const v = j.prop(name) orelse {
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".{s} = true", .{zig_name}));
        return;
    };
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".{s} = {s}", .{ zig_name, try emit.expr(e, v) }));
}

/// A prop whose value is a number: `.min = 0`.
pub fn numField(e: *emit.Emit, j: *ast.Jsx, name: []const u8, zig_name: []const u8, fields: *std.ArrayList([]const u8)) diag.Error!void {
    const v = j.prop(name) orelse return;
    _ = try numberOf(e, v, name);
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".{s} = {s}", .{ zig_name, try emit.expr(e, v) }));
}

/// The widget's call, then its handlers, in a block of its own.
fn widget(e: *emit.Emit, j: *ast.Jsx, call: []const u8, change: Change, s: *emit.Signal) diag.Error!void {
    const it = try e.tempName("it");
    const kept = j.prop("onChange") != null or (change == .result and j.prop("onSubmit") != null);
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    if (kept) {
        try e.line("const {s} = {s};", .{ it, call });
    } else try e.line("_ = {s};", .{call});
    if (j.prop("onChange")) |h| {
        try e.line("if ({s}{s}) {{", .{ it, if (change == .result) ".changed" else "" });
        e.indent += 1;
        try emit.handlerWith(e, h, .{ .text = try emit.signalRead(e.x.a, s), .ty = s.ty });
        e.indent -= 1;
        try e.line("}}", .{});
    }
    if (change == .result) {
        if (j.prop("onSubmit")) |h| {
            try e.line("if ({s}.submitted) {{", .{it});
            e.indent += 1;
            try emit.handler(e, h);
            e.indent -= 1;
            try e.line("}}", .{});
        }
    }
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// Whether a widget reports through a `Result` (`.changed`, `.submitted`)
/// or returns whether it changed.
const Change = enum { result, bool };

/// `<TextField value={name()} placeholder="Name" password onSubmit={…} />`:
/// the field edits the signal's buffer.
pub fn textField(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const s = try boundSignal(e, j, "value", .string);
    if (!s.text_buffer) return e.x.fail(j.line, "'{s}' is not a TextField's buffer: it is bound with value={s}() where it is declared", .{ s.name, s.name });
    var fields: std.ArrayList([]const u8) = .empty;
    if (j.prop("placeholder")) |v| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".placeholder = {s}", .{try stringProp(e, v, "placeholder")}));
    if (j.prop("suggestion")) |v| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".suggestion = {s}", .{try stringProp(e, v, "suggestion")}));
    if (j.prop("width")) |v| {
        _ = try numberOf(e, v, "width");
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".width = .{{ .px = {s} }}", .{try emit.expr(e, v)}));
    }
    try numField(e, j, "size", "size", &fields);
    try boolField(e, j, "password", "password", &fields);
    try boolField(e, j, "bare", "bare", &fields);
    try boolField(e, j, "mono", "mono", &fields);
    try boolField(e, j, "multiline", "multiline", &fields);
    try boolField(e, j, "selectAllOnFocus", "select_all_on_focus", &fields);
    const call = try std.fmt.allocPrint(e.x.a, "ui.textField(c, &s.{s}, {s})", .{ s.name, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
    try widget(e, j, call, .result, s);
}

/// `<Checkbox checked={on()}>Agree</Checkbox>`, or `<Toggle>`: the widget
/// flips the signal itself, as it takes the field's pointer.
pub fn check(e: *emit.Emit, j: *ast.Jsx, comptime name: []const u8) diag.Error!void {
    const s = try boundSignal(e, j, "checked", .boolean);
    const title = if (j.children.len > 0) try emit.title(e, j) else if (j.prop("title")) |t| try stringProp(e, t, "title") else return e.x.fail(j.line, "<{s}> needs its title: its text, or title=\"…\"", .{name});
    if (j.has("onChange") and j.prop("onChange") == null) return e.x.fail(j.line, "<{s}>'s onChange is a function: onChange={{(on) => …}}", .{name});
    const call = try std.fmt.allocPrint(e.x.a, "ui.{s}(c, {s}, &s.{s})", .{ name, title, s.name });
    try widget(e, j, call, .bool, s);
}

/// `<Slider value={volume()} min={0} max={1} width={200} label="Volume" />`:
/// the signal holds a float (`signal(0.0)`).
pub fn slider(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const s = try boundSignal(e, j, "value", .number);
    if (!emit.eq(s.zig_type, "f32")) return e.x.fail(j.line, "'{s}' is a whole number: a slider's signal holds a float, signal(0.0)", .{s.name});
    var fields: std.ArrayList([]const u8) = .empty;
    try numField(e, j, "min", "min", &fields);
    try numField(e, j, "max", "max", &fields);
    if (j.prop("width")) |v| {
        _ = try numberOf(e, v, "width");
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".width = .{{ .px = {s} }}", .{try emit.expr(e, v)}));
    }
    if (j.prop("label")) |v| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".label = {s}", .{try stringProp(e, v, "label")}));
    const call = try std.fmt.allocPrint(e.x.a, "ui.slider(c, &s.{s}, {s})", .{ s.name, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
    try widget(e, j, call, .bool, s);
}

/// `<Segmented value={tab()} options={["Day", "Week"]} />`: one choice out
/// of a list, bound to the signal that holds it.
pub fn segmented(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const s = try boundSignal(e, j, "value", null);
    const list = try pickers.options(e, j, pickers.segmented_wording);
    const union_values = if (s.ty == .name) e.types.unionValues(s.ty.name) else null;
    // A number signal holds the choice's place, not its words: the write is
    // the index, and a string's is the option itself.
    const is_number = s.ty == .number;
    const write = if (is_number)
        try emit.signalWrite(e.x.a, s, "@as(i32, @intCast(chosen))")
    else if (union_values != null)
        try emit.signalWrite(e.x.a, s, try std.fmt.allocPrint(e.x.a, "tsxTag({s}, opts[chosen])", .{s.ty.name}))
    else
        try emit.signalWrite(e.x.a, s, "opts[chosen]");
    try e.line("{{", .{});
    e.indent += 1;
    try e.line("const opts: []const []const u8 = &.{{ {s} }};", .{list});
    if (is_number) {
        try e.line("var chosen: usize = if (s.{s} < 0) 0 else @min(@as(usize, @intCast(s.{s})), opts.len - 1);", .{ s.name, s.name });
    } else if (s.ty == .string or union_values != null) {
        try e.line("var chosen: usize = 0;", .{});
        const read = if (union_values != null)
            try std.fmt.allocPrint(e.x.a, "@tagName({s})", .{try emit.signalRead(e.x.a, s)})
        else
            try emit.signalRead(e.x.a, s);
        try e.line("for (opts, 0..) |o, at| {{ if (std.mem.eql(u8, o, {s})) {{ chosen = at; break; }} }}", .{read});
    } else return e.x.fail(j.line, "a Segmented's value signal holds a string or a number, not a {s}", .{typeName(s.ty)});
    try e.line("if (ui.segmented(c, opts, &chosen)) {s};", .{write});
    e.indent -= 1;
    try e.line("}}", .{});
}

/// What a widget that draws itself refuses: a class (with the prop that
/// replaces it), children (it has none), and a prop it doesn't take (a
/// typo). `says` lists the props it does take; `empty` words a child's
/// refusal.
pub fn refused(e: *emit.Emit, j: *ast.Jsx, props: []const []const u8, says: []const u8, instead: []const u8, comptime empty: []const u8) diag.Error!void {
    if (j.children.len > 0) return e.x.fail(j.line, empty, .{j.name});
    try unknownProps(e, j, props, says, instead);
}

/// The same, for an element that draws itself *around* what is written in
/// it: a class, with the prop to say instead, and a prop it doesn't take.
/// Its children are its own.
pub fn unknownProps(e: *emit.Emit, j: *ast.Jsx, props: []const []const u8, says: []const u8, instead: []const u8) diag.Error!void {
    for (j.props) |p| {
        if (!emit.eq(p.name, "class") and !emit.eq(p.name, "className")) continue;
        return e.x.fail(p.line, "'{s}' on a <{s}>: {s}", .{ p.name, j.name, instead });
    }
    for (j.props) |p| {
        if (emit.eq(p.name, "key")) continue;
        var known = false;
        for (props) |k| if (emit.eq(k, p.name)) {
            known = true;
        };
        if (!known) return e.x.fail(p.line, "<{s}> takes {s}", .{ j.name, says });
    }
}

/// A prop that is one of a fixed set of names, refused by name when it is
/// not one: `variant="pill"`, and `says` lists the rest.
pub fn nameOf(e: *emit.Emit, v: *ast.Expr, prop: []const u8, names: []const []const u8, says: []const u8) diag.Error![]const u8 {
    const name = switch (v.kind) {
        .string => |x| x,
        else => return e.x.fail(v.line, "{s} is a name here: {s}=\"{s}\"", .{ prop, prop, names[0] }),
    };
    for (names) |x| if (emit.eq(name, x)) return x;
    // "a side", "an okVariant": the prop's own name, said properly.
    const article: []const u8 = if (prop.len > 0 and std.mem.indexOfScalar(u8, "aeiou", std.ascii.toLower(prop[0])) != null) "an" else "a";
    return e.x.fail(v.line, "'{s}' is not {s} {s}: {s}", .{ name, article, prop, says });
}

/// A prop that is words: `title="Details"`, or a string the frame holds.
/// A sample of what to write is given for the refusal. Null when the prop
/// is not there at all, which the element itself decides about.
pub fn words(e: *emit.Emit, j: *ast.Jsx, prop: []const u8, sample: []const u8) diag.Error!?[]const u8 {
    const v = j.prop(prop) orelse return null;
    if (v.kind == .string) return try emit.expr(e, v);
    if (emit.typeOf(e, v)) |ty| if (ty == .string) return try emit.expr(e, v);
    return e.x.fail(v.line, "{s} is a string: {s}=\"{s}\"", .{ prop, prop, sample });
}

/// A prop that is a whole number, as the text it is written as: `index={0}`.
/// Null when the prop is not there.
pub fn numberProp(e: *emit.Emit, j: *ast.Jsx, prop: []const u8, sample: []const u8) diag.Error!?[]const u8 {
    const v = j.prop(prop) orelse return null;
    if (v.kind != .number) return e.x.fail(v.line, "{s} is a whole number: {s}={{{s}}}", .{ prop, prop, sample });
    return try emit.expr(e, v);
}

/// A prop that is a whole number, as a field: `.width = 440`.
pub fn numberField(e: *emit.Emit, j: *ast.Jsx, name: []const u8, zig_name: []const u8, sample: []const u8, fields: *std.ArrayList([]const u8)) diag.Error!void {
    const n = try numberProp(e, j, name, sample) orelse return;
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".{s} = {s}", .{ zig_name, n }));
}

/// A prop that is on or off: `closeButton` alone, or `closeButton={on}`.
pub fn flagField(e: *emit.Emit, j: *ast.Jsx, name: []const u8, zig_name: []const u8, fields: *std.ArrayList([]const u8)) diag.Error!void {
    if (!j.has(name)) return;
    const v = j.prop(name) orelse {
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".{s} = true", .{zig_name}));
        return;
    };
    if (emit.typeOf(e, v)) |ty| if (ty != .boolean) return e.x.fail(v.line, "{s} is on or off: {s} alone, or {s}={{on}}", .{ name, name, name });
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".{s} = {s}", .{ zig_name, try emit.expr(e, v) }));
}
