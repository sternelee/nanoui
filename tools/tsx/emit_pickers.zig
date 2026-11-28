//! The pickers: `Select`, a list that opens under its button, `RadioGroup`,
//! one of a few options given its own row, and `NumberInput`, a number with −
//! and +. Each is a `kit` widget bound to the signal it shows, so the choice
//! it reports is written back through that signal's setter.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const controls = @import("emit_controls.zig");
const emit_jsx_mod = @import("emit_jsx.zig");

/// What a bad `options` is refused with, worded for the element that has it:
/// `{s}` is that element's name.
/// The sentences an array-of-literals prop says, one set per element and its
/// prop. Every one takes the element's name, and nothing else: what it calls
/// the prop is the instance's to spell out.
pub const Wording = struct {
    /// The prop itself is missing.
    missing: []const u8 = "<{s}> needs options={{[\"a\", \"b\"]}}",
    /// Not an array, or empty.
    not_array: []const u8 = "a <{s}>'s options are an array of strings: options={{[\"a\", \"b\"]}}",
    empty: []const u8 = "a <{s}> needs at least one option",
    /// A spread names no values.
    spread: []const u8 = "a <{s}>'s options are written out: a spread names no choices",
    /// One of its items is not what it wants.
    not_item: []const u8 = "a <{s}>'s options are strings",
};

/// What one of the list's items is: the reader checks it before the caller
/// writes it, so the sentence for a wrong one names the element, not the item.
pub const Form = enum { string, number, object };

/// `Segmented`'s own sentences, word for word: it has said one thing for an
/// array that is not one, or is empty, since it was the only picker.
pub const segmented_wording = Wording{
    .missing = "a {s}'s options are an array of strings",
    .not_array = "a {s}'s options are an array of strings",
    .empty = "a {s}'s options are an array of strings",
    .spread = "a {s}'s options are written out",
    .not_item = "a {s}'s options are strings",
};

/// `Select` and its siblings.
pub const picker_wording: Wording = .{};

const select_props = [_][]const u8{ "options", "value", "placeholder", "width", "disabled", "onChange" };
const radio_props = [_][]const u8{ "options", "value", "horizontal", "disabled", "onChange" };
const number_props = [_][]const u8{ "value", "min", "max", "step", "decimals", "width", "onChange" };

/// The options of a picker: `options={["a", "b"]}`, each a string literal, as
/// the Zig list the widget draws. `Segmented` reads its options from here too.
/// The choices of a picker: `options={["a", "b"]}`, each a string literal,
/// as the Zig list the widget draws. `Segmented` reads its options from here
/// too; a `Tabs`'s choices are `items`, an `AvatarGroup`'s `names`, so the
/// prop is named.
pub fn options(e: *emit.Emit, j: *ast.Jsx, comptime w: Wording) diag.Error![]const u8 {
    return named(e, j, "options", w);
}

/// A prop whose value is a list written out where it is — `options={["a"]}`,
/// `items={[…]}` — reduced to the commas between its items by `write`. A panel
/// and a number are lists of the same shape and of different items, so what
/// one item is, and how it is written, is the caller's.
pub fn literal(e: *emit.Emit, j: *ast.Jsx, prop: []const u8, comptime w: Wording, comptime form: Form, comptime write: fn (*emit.Emit, *ast.Expr) diag.Error![]const u8) diag.Error![]const u8 {
    const value = j.prop(prop) orelse return e.x.fail(j.line, w.missing, .{j.name});
    if (value.kind != .array) return e.x.fail(value.line, w.not_array, .{j.name});
    if (value.kind.array.len == 0) return e.x.fail(value.line, w.empty, .{j.name});
    var list: std.ArrayList(u8) = .empty;
    for (value.kind.array, 0..) |item, i| {
        const ex = switch (item) {
            .expr => |ex| ex,
            .spread => return e.x.fail(value.line, w.spread, .{j.name}),
        };
        const right = switch (form) {
            .string => ex.kind == .string,
            .number => ex.kind == .number or ex.kind == .decimal,
            .object => ex.kind == .object,
        };
        if (!right) return e.x.fail(ex.line, w.not_item, .{j.name});
        if (i > 0) try list.appendSlice(e.x.a, ", ");
        try list.appendSlice(e.x.a, try write(e, ex));
    }
    return list.items;
}

/// One option of a picker: quoted.
fn oneOption(e: *emit.Emit, ex: *ast.Expr) diag.Error![]const u8 {
    return emit.quote(e.x.a, ex.kind.string);
}

pub fn named(e: *emit.Emit, j: *ast.Jsx, prop: []const u8, comptime w: Wording) diag.Error![]const u8 {
    return literal(e, j, prop, w, .string, oneOption);
}

/// `<Select value={filter()} options={["all", "open", "done"]} width={130} />`:
/// one choice out of a list, under the button that opens it. A value no option
/// holds is no choice at all, so the placeholder shows.
pub fn select(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try picker(e, j, .select);
}

/// `<RadioGroup value={kind()} options={["Small", "Large"]} horizontal />`:
/// the one option the signal holds, always one of them.
pub fn radioGroup(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try picker(e, j, .radio);
}

/// `<NumberInput value={estimate()} min={5} max={120} step={5} />`: a number
/// the widget edits through the signal's own pointer.
pub fn numberInput(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &number_props, "value, min, max, step, decimals, width and onChange", "say width={110} instead", draws_options);
    const s = try controls.boundSignal(e, j, "value", null);
    // The widget adds and subtracts in the signal's own `f64`.
    if (!emit.eq(s.zig_type, "f64")) return e.x.fail(j.line, "'{s}' holds an {s}: a <NumberInput> edits an f64, so say signal<f64>(0)", .{ s.name, s.zig_type });
    var fields: std.ArrayList([]const u8) = .empty;
    try controls.numField(e, j, "min", "min", &fields);
    try controls.numField(e, j, "max", "max", &fields);
    try controls.numField(e, j, "step", "step", &fields);
    try controls.numField(e, j, "decimals", "decimals", &fields);
    try controls.numField(e, j, "width", "width", &fields);
    e.uses_kit = true;
    const call = try std.fmt.allocPrint(e.x.a, "kit.numberInput(c, &s.{s}, {s})", .{ s.name, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
    const h = j.prop("onChange") orelse {
        try e.line("_ = {s};", .{call});
        return;
    };
    // The widget wrote through the pointer, so the signal holds the new value.
    try e.line("if ({s}) {{", .{call});
    e.indent += 1;
    try emit.handlerWith(e, h, .{ .text = try emit.signalRead(e.x.a, s), .ty = s.ty });
    e.indent -= 1;
    try e.line("}}", .{});
}

/// What a picker's signal holds, and so how its choice is read and written: a
/// string, a union (by its tag), or a number (an index).
const Choice = enum { text, tag, index };

/// A `Select` has "nothing chosen" — the placeholder; a `RadioGroup` always
/// shows one of its options.
const Shape = enum { select, radio };

fn picker(e: *emit.Emit, j: *ast.Jsx, comptime shape: Shape) diag.Error!void {
    const props: []const []const u8 = switch (shape) {
        .select => &select_props,
        .radio => &radio_props,
    };
    const says: []const u8 = switch (shape) {
        .select => "options, value, placeholder, width, disabled and onChange",
        .radio => "options, value, horizontal, disabled and onChange",
    };
    // A RadioGroup draws its rows at their own width, so it is not sized.
    const instead: []const u8 = switch (shape) {
        .select => "say width={140} instead",
        .radio => "it draws its own rows: say horizontal to put them on one line",
    };
    try controls.refused(e, j, props, says, instead, draws_options);
    const s = try controls.boundSignal(e, j, "value", null);
    const list = try options(e, j, picker_wording);
    const what = try choiceOf(e, j, s);
    var fields: std.ArrayList([]const u8) = .empty;
    if (shape == .select) {
        if (j.prop("placeholder")) |v| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".placeholder = {s}", .{try controls.stringProp(e, v, "placeholder")}));
        try controls.numField(e, j, "width", "width", &fields);
    } else try controls.boolField(e, j, "horizontal", "horizontal", &fields);
    try controls.boolField(e, j, "disabled", "disabled", &fields);
    e.uses_kit = true;
    // The open list is the context's own state, keyed by this: two `Select`s
    // in one row must not share it.
    var id: []const u8 = "";
    if (shape == .select) {
        e.selects += 1;
        id = try std.fmt.allocPrint(e.x.a, "tsx_select_{d}", .{e.selects - 1});
    }
    const read = switch (what) {
        .tag => try std.fmt.allocPrint(e.x.a, "@tagName({s})", .{try emit.signalRead(e.x.a, s)}),
        else => try emit.signalRead(e.x.a, s),
    };
    try e.line("{{", .{});
    e.indent += 1;
    try e.line("const opts: []const []const u8 = &.{{ {s} }};", .{list});
    // What the signal holds now, as the index of the option showing it.
    if (shape == .radio and what == .index) {
        try e.line("var chosen: usize = if ({s} < 0) 0 else @min(@as(usize, @intCast({s})), opts.len - 1);", .{ read, read });
    } else if (shape == .radio) {
        try e.line("var chosen: usize = 0;", .{});
    } else {
        try e.line("var chosen: ?usize = null;", .{});
        if (what == .index) try e.line("if ({s} >= 0) chosen = @min(@as(usize, @intCast({s})), opts.len - 1);", .{ read, read });
    }
    if (what != .index) {
        try e.line("for (opts, 0..) |o, at| {{", .{});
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
    const call = switch (shape) {
        .select => try std.fmt.allocPrint(e.x.a, "kit.select(c, {s}, opts, &chosen, {s})", .{ try emit.quote(e.x.a, id), try emit_jsx_mod.structLiteral(e.x.a, fields.items) }),
        .radio => try std.fmt.allocPrint(e.x.a, "kit.radioGroup(c, opts, &chosen, {s})", .{try emit_jsx_mod.structLiteral(e.x.a, fields.items)}),
    };
    try e.line("if ({s}) {{", .{call});
    e.indent += 1;
    try e.pushScope();
    switch (shape) {
        .select => {
            // Nothing chosen has nothing to write back.
            try e.line("if (chosen) |at| {{", .{});
            e.indent += 1;
            try e.line("{s};", .{try written(e, s, what, "at")});
            if (j.prop("onChange")) |h| try emit.handlerWith(e, h, .{ .text = try emit.signalRead(e.x.a, s), .ty = s.ty });
            e.indent -= 1;
            try e.line("}}", .{});
        },
        .radio => {
            try e.line("{s};", .{try written(e, s, what, "chosen")});
            if (j.prop("onChange")) |h| try emit.handlerWith(e, h, .{ .text = try emit.signalRead(e.x.a, s), .ty = s.ty });
        },
    }
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    e.indent -= 1;
    try e.line("}}", .{});
}

/// The signal's type as a picker reads it, refused by name when it is neither
/// a string, a union, nor a number.
fn choiceOf(e: *emit.Emit, j: *ast.Jsx, s: *emit.Signal) diag.Error!Choice {
    if (s.ty == .name and e.types.unionValues(s.ty.name) != null) return .tag;
    switch (s.ty) {
        .string => return .text,
        .number => return .index,
        else => return e.x.fail(j.line, "a <{s}>'s value signal holds a string, a union or a number, not a {s}", .{ j.name, controls.typeName(s.ty) }),
    }
}

/// The option at `at`, as the signal's own type holds it, written back.
fn written(e: *emit.Emit, s: *emit.Signal, what: Choice, at: []const u8) diag.Error![]const u8 {
    const value = switch (what) {
        .tag => try std.fmt.allocPrint(e.x.a, "tsxTag({s}, opts[{s}])", .{ s.ty.name, at }),
        .text => try std.fmt.allocPrint(e.x.a, "opts[{s}]", .{at}),
        .index => try std.fmt.allocPrint(e.x.a, "@intCast({s})", .{at}),
    };
    return emit.signalWrite(e.x.a, s, value);
}

/// What a picker says about a child: it draws its options.
const draws_options = "a <{s}> is empty: it draws its options";
