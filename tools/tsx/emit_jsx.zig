//! Elements as widgets: a box is a `ui.div(c)` chain, a `Text` a `ui.text`,
//! a `Button` a `ui.button`, and a component a call to its function.
const std = @import("std");
const ast = @import("ast.zig");
const emit = @import("emit.zig");
const style = @import("style.zig");
const diag = @import("diag.zig");
const list_emit = @import("emit_list.zig");
const controls = @import("emit_controls.zig");
const image_emit = @import("emit_image.zig");
const pickers = @import("emit_pickers.zig");
const display = @import("emit_display.zig");
const nav = @import("emit_nav.zig");
const overlay = @import("emit_overlay.zig");
const toast = @import("emit_toast.zig");
const components = @import("emit_components.zig");
const layout = @import("emit_layout.zig");
const media = @import("emit_media.zig");
const date = @import("emit_date.zig");
const data = @import("emit_data.zig");
const flow = @import("emit_flow.zig");
const rows = @import("emit_rows.zig");
const painter = @import("emit_canvas.zig");
const overlay_emit = @import("emit_overlay.zig");

const Kind = enum { view, row, column, text, button, spacer, divider, badge, progress, kbd, icon, text_field, checkbox, toggle, slider, segmented, image, svg, select, radio_group, number_input, avatar, avatar_group, tabs, pagination, collapsible, accordion, dialog, sheet, menu, popover, toaster, tooltip, tree, tree_item, table, table_row, table_cell, command, combobox, carousel, scroll, safe_area, toolbar, title_bar, text_view, link, hover_card, otp_input, alert_dialog, calendar, date_picker, time_field, data_table, color_picker, if_, each, list_view, overlay, plot, diff_view, canvas, rect_shape, line_shape, circle_shape, ring_shape, split_view, nav_stack, dock_area, custom };

const Entry = struct { name: []const u8, kind: Kind };

/// Every element the compiler knows, by name: what the declarations cover.
pub const builtins = [_]Entry{
    .{ .name = "View", .kind = .view },                .{ .name = "Row", .kind = .row },
    .{ .name = "Column", .kind = .column },            .{ .name = "Text", .kind = .text },
    .{ .name = "Button", .kind = .button },            .{ .name = "Spacer", .kind = .spacer },
    .{ .name = "Divider", .kind = .divider },          .{ .name = "Badge", .kind = .badge },
    .{ .name = "Progress", .kind = .progress },        .{ .name = "Kbd", .kind = .kbd },
    .{ .name = "Icon", .kind = .icon },                .{ .name = "TextField", .kind = .text_field },
    .{ .name = "Checkbox", .kind = .checkbox },        .{ .name = "Toggle", .kind = .toggle },
    .{ .name = "Slider", .kind = .slider },            .{ .name = "Segmented", .kind = .segmented },
    .{ .name = "Image", .kind = .image },              .{ .name = "Svg", .kind = .svg },
    .{ .name = "Select", .kind = .select },            .{ .name = "RadioGroup", .kind = .radio_group },
    .{ .name = "NumberInput", .kind = .number_input }, .{ .name = "Avatar", .kind = .avatar },
    .{ .name = "AvatarGroup", .kind = .avatar_group }, .{ .name = "Tabs", .kind = .tabs },
    .{ .name = "Pagination", .kind = .pagination },    .{ .name = "Collapsible", .kind = .collapsible },
    .{ .name = "Accordion", .kind = .accordion },      .{ .name = "Dialog", .kind = .dialog },
    .{ .name = "Sheet", .kind = .sheet },              .{ .name = "Toaster", .kind = .toaster },
    .{ .name = "Tooltip", .kind = .tooltip },          .{ .name = "Combobox", .kind = .combobox },
    .{ .name = "Carousel", .kind = .carousel },        .{ .name = "Menu", .kind = .menu },
    .{ .name = "Scroll", .kind = .scroll },            .{ .name = "SafeArea", .kind = .safe_area },
    .{ .name = "Toolbar", .kind = .toolbar },          .{ .name = "TitleBar", .kind = .title_bar },
    .{ .name = "TextView", .kind = .text_view },       .{ .name = "Link", .kind = .link },
    .{ .name = "HoverCard", .kind = .hover_card },     .{ .name = "OtpInput", .kind = .otp_input },
    .{ .name = "AlertDialog", .kind = .alert_dialog }, .{ .name = "Calendar", .kind = .calendar },
    .{ .name = "DatePicker", .kind = .date_picker },   .{ .name = "TimeField", .kind = .time_field },
    .{ .name = "DataTable", .kind = .data_table },     .{ .name = "ColorPicker", .kind = .color_picker },
    .{ .name = "If", .kind = .if_ },                   .{ .name = "Each", .kind = .each },
    .{ .name = "List", .kind = .list_view },           .{ .name = "Overlay", .kind = .overlay },
    .{ .name = "Plot", .kind = .plot },                .{ .name = "DiffView", .kind = .diff_view },
    .{ .name = "Canvas", .kind = .canvas },            .{ .name = "Rect", .kind = .rect_shape },
    .{ .name = "Line", .kind = .line_shape },          .{ .name = "Circle", .kind = .circle_shape },
    .{ .name = "Ring", .kind = .ring_shape },          .{ .name = "SplitView", .kind = .split_view },
    .{ .name = "NavStack", .kind = .nav_stack },       .{ .name = "DockArea", .kind = .dock_area },
    .{ .name = "Popover", .kind = .popover },          .{ .name = "Tree", .kind = .tree },
    .{ .name = "TreeItem", .kind = .tree_item },       .{ .name = "Table", .kind = .table },
    .{ .name = "TableRow", .kind = .table_row },       .{ .name = "TableCell", .kind = .table_cell },
    .{ .name = "Command", .kind = .command },
};

fn kindOf(name: []const u8) Kind {
    for (builtins) |b| if (emit.eq(name, b.name)) return b.kind;
    return .custom;
}

/// Whether an expression renders elements (rather than a value).
pub fn containsJsx(ex: *ast.Expr) bool {
    return switch (ex.kind) {
        .jsx => true,
        .ternary => |t| containsJsx(t.t) or containsJsx(t.f),
        .binary => |b| b.op == .and_ and containsJsx(b.r),
        else => false,
    };
}

/// An expression in a child's place: elements, a list, or text.
pub fn value(e: *emit.Emit, ex: *ast.Expr, inherited: style.TextBits) diag.Error!void {
    switch (ex.kind) {
        .jsx => |j| return element(e, j, inherited),
        .ternary => |t| {
            try e.line("if {s} {{", .{try emit.cond(e, t.cond)});
            e.indent += 1;
            try value(e, t.t, inherited);
            e.indent -= 1;
            try e.line("}} else {{", .{});
            e.indent += 1;
            try value(e, t.f, inherited);
            e.indent -= 1;
            try e.line("}}", .{});
            return;
        },
        .binary => |b| {
            if (b.op != .and_) return e.x.fail(ex.line, "this expression is not an element", .{});
            try e.line("if {s} {{", .{try emit.cond(e, b.l)});
            e.indent += 1;
            try value(e, b.r, inherited);
            e.indent -= 1;
            try e.line("}}", .{});
            return;
        },
        .call => |c| {
            if (c.callee.kind == .member and emit.eq(c.callee.kind.member.name, "map")) return list_emit.mapJsx(e, ex, inherited);
            if (c.callee.kind == .ident and e.isComponent(c.callee.kind.ident)) return elementCall(e, c.callee.kind.ident);
        },
        .ident => |name| {
            _ = name;
            if (emit.typeOf(e, ex)) |ty| if (ty == .children or ty == .callback) {
                try e.line("{s}.call(s, c);", .{try emit.expr(e, ex)});
                return;
            };
        },
        else => {},
    }
    // Anything else is text.
    try e.line("ui.text(c, tsxStr(c, {s}), {s});", .{ try emit.expr(e, ex), try textOpts(e, inherited) });
}

fn elementCall(e: *emit.Emit, name: []const u8) diag.Error!void {
    if (e.props.get(name)) |ps| if (ps.len > 0) return e.x.fail(0, "'{s}' takes props: write <{s} prop={{…}} />, not {s}()", .{ name, name, name });
    try e.line("{s}(s, c);", .{name});
}

/// `<TaskRow task={t} onToggle={() => …} />`: the component's call with its
/// props built here, each frame, as the caller sees them now.
fn componentCall(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const ps = e.props.get(j.name) orelse &.{};
    if (ps.len == 0) {
        for (j.props) |p| if (!emit.eq(p.name, "key")) return e.x.fail(p.line, "'{s}' takes no props", .{j.name});
        if (j.children.len > 0) return e.x.fail(j.line, "'{s}' takes no children: it reads the signals", .{j.name});
        // A component another file holds is called through its module, and
        // handed this file's state.
        if (e.moduleOf(j.name)) |m| {
            try e.line("{s}.{s}(s, c);", .{ m, j.name });
        } else try e.line("{s}(s, c);", .{j.name});
        return;
    }
    var has_children_prop = false;
    for (ps) |q| if (emit.eq(q.name, "children") and q.ty != null and q.ty.? == .children) {
        has_children_prop = true;
    };
    if (j.children.len > 0 and !has_children_prop) return e.x.fail(j.line, "'{s}' takes props, not children", .{j.name});
    var fields: std.ArrayList([]const u8) = .empty;
    var block_open = false;
    if (needsCtxBlock(e, j, ps)) {
        try e.line("{{", .{});
        e.indent += 1;
        block_open = true;
    }
    for (ps) |p| {
        const t = p.ty orelse .callback;
        if (t == .children) {
            if (j.children.len == 0) {
                try fields.append(e.x.a, ".children = .{}");
                continue;
            }
            var stmts: std.ArrayList(*ast.Stmt) = .empty;
            for (j.children) |ch| switch (ch) {
                .text => {},
                .expr => |ex| {
                    const st = try e.x.a.create(ast.Stmt);
                    st.* = .{ .kind = .{ .expr = ex }, .line = j.line };
                    try stmts.append(e.x.a, st);
                },
                .element => |el| {
                    const ex = try emit.newExpr(e, .{ .jsx = el }, el.line);
                    const st = try e.x.a.create(ast.Stmt);
                    st.* = .{ .kind = .{ .expr = ex }, .line = j.line };
                    try stmts.append(e.x.a, st);
                },
            };
            const block_stmt = try e.x.a.create(ast.Stmt);
            block_stmt.* = .{ .kind = .{ .block = stmts.items }, .line = j.line };
            const caps = try emit.capturesOf(e, block_stmt);
            const fn_name = try emit.newChildrenCallback(e, j.children, .{}, caps);
            if (caps.len == 0) {
                try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".children = .{{ .f = {s} }}", .{fn_name}));
            } else {
                const ctx = try e.tempName("ctx");
                try e.line("const {s} = c.alloc().create({s}_Ctx) catch return;", .{ ctx, fn_name });
                var init: std.ArrayList(u8) = .empty;
                for (caps, 0..) |b, i| {
                    if (i > 0) try init.appendSlice(e.x.a, ", ");
                    try init.print(e.x.a, ".f{d} = {s}", .{ i, try capText(e, b) });
                }
                try e.line("{s}.* = .{{ {s} }};", .{ ctx, init.items });
                try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".children = .{{ .ctx = {s}, .f = {s} }}", .{ ctx, fn_name }));
            }
            continue;
        }
        const is_callback = t == .callback or t == .callback_of;
        const v = j.prop(p.name) orelse {
            if (is_callback) continue; // a callback may be absent
            return e.x.fail(j.line, "'{s}' needs prop '{s}'", .{ j.name, p.name });
        };
        if (is_callback) {
            // A callback the caller was given is handed on as it is: the
            // component below takes the same one, with its context.
            if (v.kind == .ident) if (e.lookup(v.kind.ident)) |b| {
                const bt = b.ty orelse return e.x.fail(v.line, "'{s}' has no type: a callback prop is declared, {{p.name}}: (t: Task) => void", .{b.text});
                if (!bt.eql(t)) return e.x.fail(v.line, "'{s}' of '{s}' is a {s}, not a {s}", .{ p.name, j.name, controls.typeName(bt), controls.typeName(t) });
                if (emit.isProp(b)) {
                    if (e.probing) return e.x.fail(v.line, "a callback is handed on from the component that was given it, not from inside another callback", .{});
                    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".{s} = {s}", .{ p.name, b.text }));
                    continue;
                }
                return e.x.fail(v.line, "'{s}' of '{s}' is a callback: an arrow, {{{s}}}={{(v) => …}}, or a callback this component was given", .{ p.name, j.name, p.name });
            };
            if (v.kind != .arrow) return e.x.fail(v.line, "'{s}' of '{s}' is a callback: an arrow, {{{s}}}={{() => …}}", .{ p.name, j.name, p.name });
            const arg_ty: ?ast.Type = if (t == .callback_of) t.callback_of.* else null;
            const want: usize = @intFromBool(arg_ty != null);
            if (v.kind.arrow.params.len > want) {
                if (arg_ty == null) return e.x.fail(v.line, "'{s}' of '{s}' takes no arguments: {{{s}}}={{() => …}}", .{ p.name, j.name, p.name });
                return e.x.fail(v.line, "'{s}' of '{s}' takes one argument: {{{s}}}={{(v) => …}}", .{ p.name, j.name, p.name });
            }
            const param = if (want == 1 and v.kind.arrow.params.len == 1) v.kind.arrow.params[0] else "";
            // What the arrow reads from this call site becomes its context.
            const given: ?emit.Binding = if (arg_ty != null and param.len > 0) .{ .text = param, .ty = arg_ty } else null;
            const caps = try emit.capturesOfWith(e, v.kind.arrow.body, given);
            const fn_name = try emit.newCallbackWith(e, v, caps, arg_ty, param);
            if (caps.len == 0) {
                try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".{s} = .{{ .f = {s} }}", .{ p.name, fn_name }));
            } else {
                const ctx = try e.tempName("ctx");
                try e.line("const {s} = c.alloc().create({s}_Ctx) catch return;", .{ ctx, fn_name });
                var init: std.ArrayList(u8) = .empty;
                for (caps, 0..) |b, i| {
                    if (i > 0) try init.appendSlice(e.x.a, ", ");
                    try init.print(e.x.a, ".f{d} = {s}", .{ i, try capText(e, b) });
                }
                try e.line("{s}.* = .{{ {s} }};", .{ ctx, init.items });
                try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".{s} = .{{ .ctx = {s}, .f = {s} }}", .{ p.name, ctx, fn_name }));
            }
        } else {
            const value_text = try emit.exprAs(e, v, t);
            if (emit.typeOf(e, v)) |vt| {
                if (!vt.eql(t)) return e.x.fail(v.line, "prop '{s}' of '{s}' is a {s}, not a {s}", .{ p.name, j.name, controls.typeName(vt), controls.typeName(t) });
            }
            try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".{s} = {s}", .{ p.name, value_text }));
        }
    }
    for (j.props) |p| {
        if (emit.eq(p.name, "key")) continue;
        var known = false;
        for (ps) |q| if (emit.eq(q.name, p.name)) {
            known = true;
        };
        if (!known) return e.x.fail(p.line, "'{s}' has no prop '{s}'", .{ j.name, p.name });
    }
    const joined = try joinFields(e.x.a, fields.items);
    const call = if (e.moduleOf(j.name)) |m|
        try std.fmt.allocPrint(e.x.a, "{s}.{s}(s, c, .{{ {s} }})", .{ m, j.name, joined })
    else
        try std.fmt.allocPrint(e.x.a, "{s}(s, c, .{{ {s} }})", .{ j.name, joined });
    try e.line("{s};", .{call});
    if (block_open) {
        e.indent -= 1;
        try e.line("}}", .{});
    }
}

/// Whether a call site builds a context, and so needs a block of its own.
fn needsCtxBlock(e: *emit.Emit, j: *ast.Jsx, ps: []const ast.Prop) bool {
    for (ps) |p| {
        if (p.ty != null and p.ty.? != .callback and p.ty.? != .callback_of) continue;
        const v = j.prop(p.name) orelse continue;
        if (v.kind != .arrow) continue;
        const arg: ?ast.Type = if (p.ty != null and p.ty.? == .callback_of) p.ty.?.callback_of.* else null;
        const names = v.kind.arrow.params;
        const param: ?emit.Binding = if (arg != null and names.len > 0) .{ .text = names[0], .ty = arg } else null;
        const caps = emit.capturesOfWith(e, v.kind.arrow.body, param) catch return false;
        if (caps.len > 0) return true;
    }
    return false;
}

/// What a capture is copied from here: the name is the one the callback's
/// function reads, which may be a local, a signal or this component's prop.
fn capText(e: *emit.Emit, b: emit.Binding) diag.Error![]const u8 {
    if (e.lookup(b.text)) |found| return found.text;
    if (e.signal(b.text)) |sg| return emit.signalRead(e.x.a, sg);
    return b.text;
}

fn identExpr(e: *emit.Emit, name: []const u8) diag.Error!*ast.Expr {
    return emit.newExpr(e, .{ .ident = name }, 0);
}

fn joinFields(a: std.mem.Allocator, fields: []const []const u8) diag.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (fields, 0..) |f, i| {
        if (i > 0) try out.appendSlice(a, ", ");
        try out.appendSlice(a, f);
    }
    return out.items;
}

pub fn element(e: *emit.Emit, j: *ast.Jsx, inherited: style.TextBits) diag.Error!void {
    // The key names the element in a list (`ui.key`), read by the box or
    // the widget that follows.
    if (j.prop("key")) |k| try key(e, k);
    // A component declared in the file wins over a built-in of the same name.
    if (e.isComponent(j.name)) return componentCall(e, j);
    switch (kindOf(j.name)) {
        .view, .row, .column => try box(e, j, kindOf(j.name), inherited),
        .text => try text(e, j, inherited),
        .button => try button(e, j),
        .spacer => try e.line("ui.spacer(c);", .{}),
        .divider => try e.line("ui.divider(c);", .{}),
        .badge => try badge(e, j),
        .progress => try controls.progress(e, j),
        .kbd => try e.line("ui.kbd(c, {s});", .{try emit.title(e, j)}),
        .icon => try controls.icon(e, j),
        .text_field => try controls.textField(e, j),
        .checkbox => try controls.check(e, j, "checkbox"),
        .toggle => try controls.check(e, j, "toggle"),
        .slider => try controls.slider(e, j),
        .segmented => try controls.segmented(e, j),
        .image => try image_emit.image(e, j),
        .svg => try image_emit.svg(e, j),
        .select => try pickers.select(e, j),
        .radio_group => try pickers.radioGroup(e, j),
        .number_input => try pickers.numberInput(e, j),
        .avatar => try display.avatar(e, j),
        .avatar_group => try display.avatarGroup(e, j),
        .tabs => try nav.tabs(e, j),
        .pagination => try nav.pagination(e, j),
        .collapsible => try nav.collapsible(e, j),
        .accordion => try nav.accordion(e, j),
        .dialog => try overlay.dialog(e, j),
        .sheet => try overlay.sheet(e, j),
        .tooltip => try overlay.tooltip(e, j),
        .combobox => try components.combobox(e, j),
        .carousel => try components.carousel(e, j),
        .scroll => try layout.scroll(e, j),
        .safe_area => try layout.safeArea(e, j),
        .toolbar => try layout.toolbar(e, j),
        .title_bar => try layout.titleBar(e, j),
        .text_view => try media.textView(e, j),
        .link => try media.link(e, j),
        .hover_card => try media.hoverCard(e, j),
        .otp_input => try media.otpInput(e, j),
        .alert_dialog => try media.alertDialog(e, j),
        .calendar => try date.calendar(e, j),
        .date_picker => try date.datePicker(e, j),
        .time_field => try date.timeField(e, j),
        .data_table => try data.dataTable(e, j),
        .color_picker => try data.colorPicker(e, j),
        .if_ => try flow.if_(e, j),
        .each => try flow.each(e, j),
        .list_view => try rows.list(e, j),
        .overlay => try overlay_emit.overlay(e, j),
        .plot => try data.plot(e, j),
        .diff_view => try data.diffView(e, j),
        .canvas => try painter.canvas(e, j),
        .rect_shape => try painter.rect(e, j),
        .line_shape => try painter.line(e, j),
        .circle_shape => try painter.circle(e, j),
        .ring_shape => try painter.ring(e, j),
        .split_view => try layout.splitView(e, j),
        .nav_stack => try layout.navStack(e, j),
        .dock_area => try layout.dockArea(e, j),
        .menu => try overlay.menu(e, j),
        .popover => try overlay.popover(e, j),
        .toaster => try toast.toaster(e, j),
        .tree => try components.tree(e, j, inherited),
        .tree_item => try components.treeItem(e, j, inherited),
        .table => try components.table(e, j, inherited),
        .table_row => try components.tableRow(e, j, inherited),
        .table_cell => try components.tableCell(e, j, inherited),
        .command => try components.command(e, j),
        .custom => {
            if (!e.isComponent(j.name)) return e.x.fail(j.line, "no component named '{s}': a view's elements are View, Row, Column, Text, Button, Spacer, Divider, Badge, Progress, Kbd, Icon, TextField, Checkbox, Toggle, Slider, Segmented, Image, Svg, Select, RadioGroup, NumberInput, Avatar, AvatarGroup, Tabs, Pagination, Collapsible, Accordion, Dialog, Sheet, Menu, Popover, Toaster, Tooltip, Tree, TreeItem, Table, TableRow, TableCell, Command, Combobox, Carousel, Scroll, SafeArea, Toolbar, TitleBar, TextView, Link, HoverCard, OtpInput, AlertDialog, Calendar, DatePicker, TimeField, DataTable, ColorPicker, If, Each, List, Overlay, Plot, DiffView, Canvas, Rect, Line, Circle, Ring, SplitView, NavStack and DockArea, or a component in this file", .{j.name});
            try componentCall(e, j);
        },
    }
}

/// `key={t.id}`: a string keys by text, a number by `ui.keyInt`.
fn key(e: *emit.Emit, k: *ast.Expr) diag.Error!void {
    const k_text = try emit.expr(e, k);
    switch (emit.typeOf(e, k) orelse .number) {
        .string => try e.line("ui.key(c, {s});", .{k_text}),
        else => try e.line("ui.keyInt(c, @intCast({s}));", .{k_text}),
    }
}

fn className(e: *emit.Emit, j: *ast.Jsx) diag.Error![]const u8 {
    const v = j.prop("class") orelse j.prop("className") orelse return "";
    return switch (v.kind) {
        .string => |s| s,
        else => e.x.fail(j.line, "class is a string literal", .{}),
    };
}

fn box(e: *emit.Emit, j: *ast.Jsx, kind: Kind, inherited: style.TextBits) diag.Error!void {
    const cls = try className(e, j);
    const st = try style.parse(e.x, cls, .box, j.line);
    const bits = style.TextBits.merge(inherited, st.text);

    var chain: std.ArrayList(u8) = .empty;
    try chain.appendSlice(e.x.a, "ui.div(c)");
    if (kind == .row) try chain.appendSlice(e.x.a, ".row()");
    if (kind == .column) try chain.appendSlice(e.x.a, ".column()");
    for (st.calls.items) |call| try chain.appendSlice(e.x.a, call);
    if (st.hover) |h| {
        const call = try std.fmt.allocPrint(e.x.a, ".hover(ui.Color.hex(0x{x:0>6}))", .{h});
        try chain.appendSlice(e.x.a, call);
    }

    if (j.prop("motion")) |m| {
        const mtext = try emit.expr(e, m);
        try chain.appendSlice(e.x.a, try std.fmt.allocPrint(e.x.a, ".motion({s})", .{mtext}));
    }
    const name = try e.tempName("d");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("const {s} = {s};", .{ name, chain.items });
    try e.line("defer {s}.end();", .{name});
    if (j.prop("onPress")) |h| {
        try e.line("if ({s}.clicked()) {{", .{name});
        e.indent += 1;
        try emit.handler(e, h);
        e.indent -= 1;
        try e.line("}}", .{});
    }
    for (j.children) |child| switch (child) {
        .text => |t| try e.line("ui.text(c, tsxStr(c, {s}), {s});", .{ try emit.quote(e.x.a, t), try textOpts(e, bits) }),
        .expr => |ex| try value(e, ex, bits),
        .element => |el| try element(e, el, bits),
    };
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

fn text(e: *emit.Emit, j: *ast.Jsx, inherited: style.TextBits) diag.Error!void {
    const cls = try className(e, j);
    const st = try style.parse(e.x, cls, .text, j.line);
    var bits = style.TextBits.merge(inherited, st.text);
    if (j.prop("size")) |v| bits.size = try controls.numberOf(e, v, "size");
    if (j.prop("mono")) |_| bits.mono = true;
    if (j.prop("wrap")) |_| bits.wrap = true;
    const title = try emit.title(e, j);
    try e.line("ui.text(c, tsxStr(c, {s}), {s});", .{ title, try textOpts(e, bits) });
}

fn button(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const title = try emit.title(e, j);
    var fields: std.ArrayList([]const u8) = .empty;
    if (j.prop("variant")) |v| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".variant = .{s}", .{try variantOf(e, v)}));
    if (j.prop("size")) |v| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".size = {s}", .{try emit.expr(e, v)}));
    if (j.has("disabled")) {
        if (j.prop("disabled")) |ex| {
            try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".disabled = {s}", .{try emit.expr(e, ex)}));
        } else try fields.append(e.x.a, ".disabled = true");
    }
    const opts_text = try structLiteral(e.x.a, fields.items);

    if (j.prop("onPress")) |h| {
        const it = try e.tempName("it");
        try e.line("{{", .{});
        e.indent += 1;
        try e.pushScope();
        try e.line("const {s} = ui.button(c, {s}, {s});", .{ it, title, opts_text });
        try e.line("if ({s}.clicked) {{", .{it});
        e.indent += 1;
        try emit.handler(e, h);
        e.indent -= 1;
        try e.line("}}", .{});
        e.popScope();
        e.indent -= 1;
        try e.line("}}", .{});
        return;
    }
    try e.line("_ = ui.button(c, {s}, {s});", .{ title, opts_text });
}

fn variantOf(e: *emit.Emit, v: *ast.Expr) diag.Error![]const u8 {
    const name = switch (v.kind) {
        .string => |s| s,
        else => return e.x.fail(v.line, "variant is a string: \"primary\", \"secondary\", \"ghost\" or \"danger\"", .{}),
    };
    const variants = [_][]const u8{ "primary", "secondary", "ghost", "danger" };
    for (variants) |x| if (emit.eq(name, x)) return x;
    return e.x.fail(v.line, "'{s}' is not a button variant", .{name});
}

pub fn badge(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    const title = try emit.title(e, j);
    var c: u32 = 0x2563eb;
    if (j.prop("color")) |v| {
        const name = switch (v.kind) {
            .string => |s| s,
            else => return e.x.fail(v.line, "a badge's colour is a name: color=\"blue-600\"", .{}),
        };
        c = style.color(name) orelse return e.x.fail(v.line, "'{s}' is not a colour", .{name});
    }
    try e.line("ui.badge(c, {s}, ui.Color.hex(0x{x:0>6}));", .{ title, c });
}

pub fn textOpts(e: *emit.Emit, bits: style.TextBits) diag.Error![]const u8 {
    var fields: std.ArrayList([]const u8) = .empty;
    if (bits.size) |v| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".size = {d}", .{v}));
    if (bits.weight) |w| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".weight = {s}", .{w}));
    if (bits.theme_color) |c| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".color = {s}", .{c}));
    if (bits.color) |c| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".color = ui.Color.hex(0x{x:0>6})", .{c}));
    if (bits.mono) try fields.append(e.x.a, ".mono = true");
    if (bits.wrap) try fields.append(e.x.a, ".wrap = true");
    if (bits.truncate) try fields.append(e.x.a, ".truncate = .ellipsis");
    if (bits.tabular) try fields.append(e.x.a, ".tabular = true");
    return structLiteral(e.x.a, fields.items);
}

/// `.{ .a = 1, .b = 2 }` on one line, or `.{}`.
pub fn structLiteral(a: std.mem.Allocator, fields: []const []const u8) diag.Error![]const u8 {
    if (fields.len == 0) return ".{}";
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, ".{ ");
    for (fields, 0..) |f, i| {
        if (i > 0) try out.appendSlice(a, ", ");
        try out.appendSlice(a, f);
    }
    try out.appendSlice(a, " }");
    return out.items;
}

/// Render a component's children where it calls `children()`.
pub fn children(e: *emit.Emit, chs: []const ast.JsxChild, inherited: style.TextBits) diag.Error!void {
    for (chs) |child| switch (child) {
        .text => |t| try e.line("ui.text(c, tsxStr(c, {s}), {s});", .{ try emit.quote(e.x.a, t), try textOpts(e, inherited) }),
        .expr => |ex| try value(e, ex, inherited),
        .element => |el| try element(e, el, inherited),
    };
}
