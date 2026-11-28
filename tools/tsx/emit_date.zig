//! Calendar, DatePicker and TimeField: the month grid, the field that opens
//! it, and the hour and minute a day carries.
//!
//! The framework has no date type of its own, so all three are bound to one
//! string signal: a day is `"2026-11-28"` and a time is `"09:30"`, which is
//! what the value is — a plain `signal("")`, never a `TextField`'s buffer.
//! The maths a grid needs — the weekday a month starts on, the days a month
//! has, the day `n` days on — is written into the file's preamble
//! (`tsxDate`, `tsxTime`, `tsxDaysIn`, `tsxFirstWeekday`, `tsxAddDays`), and
//! only when one of these three is used.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const controls = @import("emit_controls.zig");

/// What a `<Calendar>` takes: the day its signal holds.
const calendar_props = [_][]const u8{"value"};

/// `<Calendar value={day()} />`: a month grid — the month's name and year
/// between two arrows, the seven weekday initials, and six weeks of days. The
/// day the signal holds is tinted, and a press on a cell writes its date. The
/// month shown starts at the value's and is kept in the context
/// (`c.state([2]i32, "cal_month")`), so the arrows move the grid without
/// writing a value: only a press on a day does that.
pub fn calendar(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &calendar_props, "value", "it draws its own month: put a class on what wraps it", "a <{s}> is empty: it draws its own month grid");
    const s = try daySignal(e, j);
    const day = try e.tempName("day");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("const {s} = {s};", .{ day, try emit.signalRead(e.x.a, s) });
    try monthGrid(e, s, day, null);
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// What a `<DatePicker>` takes: the day, the words a day that is not chosen
/// yet shows, and the field's width.
const date_picker_props = [_][]const u8{ "value", "placeholder", "width" };

/// `<DatePicker value={day()} placeholder="Due" width={200} />`: a field
/// showing the day (or the placeholder while the signal is empty), and under
/// it the same month grid a `<Calendar>` draws, while `c.state(bool,
/// "dp_open")` is true. A press on the field opens and shuts it; a press on a
/// day writes the day and shuts it.
pub fn datePicker(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &date_picker_props, "value, placeholder and width", "it draws its own field: put a class on what wraps it", "a <{s}> is empty: it draws its own field and panel");
    const s = try daySignal(e, j);
    const words = try controls.words(e, j, "placeholder", "Due") orelse "\"\"";
    var width: []const u8 = "180";
    if (j.prop("width")) |v| {
        _ = try controls.numberOf(e, v, "width");
        width = try emit.expr(e, v);
    }
    const day = try e.tempName("day");
    const open = try e.tempName("open");
    const box = try e.tempName("d");
    const field = try e.tempName("field");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("const {s} = {s};", .{ day, try emit.signalRead(e.x.a, s) });
    try e.line("const {s} = c.state(bool, \"dp_open\");", .{open});
    try e.line("const {s} = ui.div(c).column().gap(4);", .{box});
    try e.line("defer {s}.end();", .{box});
    // The field: the day, or the placeholder in the muted colour until one is.
    try e.line("const {s} = ui.pressable(c, .{{ .width = .{{ .px = {s} }}, .padding = .xy(10, 7), .radius = 8, .background = c.theme.surface, .border = c.theme.border, .align_items = .center }}, c.theme.surface_hover);", .{ field, width });
    try e.line("ui.text(c, if ({s}.len == 0) {s} else {s}, .{{ .size = 13, .color = if ({s}.len == 0) c.theme.muted else c.theme.text }});", .{ day, words, day, day });
    try e.line("c.end();", .{});
    try e.line("if ({s}.clicked) {s}.* = !{s}.*;", .{ field, open, open });
    try e.line("if ({s}.*) {{", .{open});
    e.indent += 1;
    try e.pushScope();
    try monthGrid(e, s, day, try std.fmt.allocPrint(e.x.a, "{s}.* = false", .{open}));
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// What a `<TimeField>` takes: the time, and how many minutes a press of an
/// arrow steps by.
const time_field_props = [_][]const u8{ "value", "step" };

/// `<TimeField value={at()} />`: the time in a field as `HH:MM`, with a `−`
/// and a `+` button stepping by `step` minutes (15 by default). The minute of
/// the day is clamped to one — 23:55 and a step of 15 is 00:10 — and written
/// back as the string the signal holds (`c.print("{d:0>2}:{d:0>2}", …)`).
pub fn timeField(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &time_field_props, "value and step", "it draws its own field: put a class on what wraps it", "a <{s}> is empty: it draws its own field");
    const s = try timeSignal(e, j);
    var step: i32 = 15;
    if (j.prop("step")) |v| {
        if (v.kind != .number) return e.x.fail(v.line, "a <TimeField>'s step is a whole number of minutes: step={{15}}", .{});
        const by: i32 = @intFromFloat(v.kind.number);
        if (by < 1 or by > 1440) return e.x.fail(v.line, "a <TimeField> steps by 1 to 1440 minutes, not {d}", .{by});
        step = by;
    }
    e.uses_date = true;
    e.uses_kit = true;
    const at = try e.tempName("at");
    const hm = try e.tempName("hm");
    const mins = try e.tempName("mins");
    const row = try e.tempName("d");
    const field = try e.tempName("d");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("const {s} = {s};", .{ at, try emit.signalRead(e.x.a, s) });
    // The minute of the day the field shows, and the buttons step.
    try e.line("const {s} = tsxTime({s});", .{ hm, at });
    try e.line("const {s} = {s}[0] * 60 + {s}[1];", .{ mins, hm, hm });
    try e.line("const {s} = ui.div(c).row().itemsCenter().gap(6);", .{row});
    try e.line("defer {s}.end();", .{row});
    try stepButton(e, s, mins, -step);
    try e.line("const {s} = ui.div(c).w(64).px(8).py(6).itemsCenter().justifyCenter().rounded(8).bg(c.theme.surface).border(c.theme.border);", .{field});
    try e.line("defer {s}.end();", .{field});
    try e.line("ui.text(c, c.print(\"{{d:0>2}}:{{d:0>2}}\", .{{ @as(u32, @intCast(@divTrunc({s}, 60))), @as(u32, @intCast(@mod({s}, 60))) }}), .{{ .size = 13, .tabular = true }});", .{ mins, mins });
    try stepButton(e, s, mins, step);
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// One of a `<TimeField>`'s buttons: `−` when `by` is negative, `+` when it
/// is not. Its press moves the minute of the day, which wraps at midnight.
fn stepButton(e: *emit.Emit, s: *emit.Signal, mins: []const u8, by: i32) diag.Error!void {
    const label = if (by < 0) "\xe2\x88\x92" else "+";
    try e.line("if (kit.button(c, \"{s}\", .{{ .size = .sm }}).clicked) {{", .{label});
    e.indent += 1;
    const next = try e.tempName("m");
    try e.line("const {s} = @mod({s} {s} {d}, 1440);", .{ next, mins, if (by < 0) "-" else "+", @abs(by) });
    const written = try std.fmt.allocPrint(e.x.a, "c.print(\"{{d:0>2}}:{{d:0>2}}\", .{{ @as(u32, @intCast(@divTrunc({s}, 60))), @as(u32, @intCast(@mod({s}, 60))) }})", .{ next, next });
    try e.line("{s};", .{try emit.signalWrite(e.x.a, s, written)});
    e.indent -= 1;
    try e.line("}}", .{});
}

/// The month grid a `<Calendar>` is and a `<DatePicker>` opens, drawn in the
/// block its caller opened: the panel, the month's name between two arrows,
/// the weekday initials, and six weeks of days. `read` is the value, already
/// read; `close` is what a press on a day does besides writing it.
fn monthGrid(e: *emit.Emit, s: *emit.Signal, read: []const u8, close: ?[]const u8) diag.Error!void {
    e.uses_date = true;
    e.uses_kit = true;
    const cal = try e.tempName("cal");
    const at = try e.tempName("at");
    const panel = try e.tempName("d");
    const head = try e.tempName("d");
    const names = try e.tempName("names");
    const weekday = try e.tempName("d");
    const first = try e.tempName("first");
    const grid = try e.tempName("d");
    const week = try e.tempName("d");
    const day = try e.tempName("day");
    const on = try e.tempName("on");
    const cell = try e.tempName("d");
    // The month shown starts at the value's; only the arrows move it.
    try e.line("const {s} = c.state([2]i32, \"cal_month\");", .{cal});
    try e.line("const {s} = tsxDate({s});", .{ at, read });
    try e.line("if ({s}[1] == 0) {{", .{cal});
    e.indent += 1;
    try e.line("{s}[0] = {s}[0];", .{ cal, at });
    try e.line("{s}[1] = {s}[1];", .{ cal, at });
    e.indent -= 1;
    try e.line("}}", .{});
    // The panel: a month's name between two arrows, which page the month and
    // leave the value where it is.
    try e.line("const {s} = ui.div(c).column().p(8).gap(4).rounded(10).bg(c.theme.surface).border(c.theme.border).shadowMd();", .{panel});
    try e.line("const {s} = ui.div(c).row().itemsCenter().justifyBetween().gap(4);", .{head});
    // closed below, so what follows is a sibling, not a child
    try e.line("if (kit.iconButton(c, \"chevron.left\", .{{ .size = .sm }}).clicked) {{", .{});
    e.indent += 1;
    try e.line("{s}[1] -= 1;", .{cal});
    try e.line("if ({s}[1] < 1) {{", .{cal});
    e.indent += 1;
    try e.line("{s}[1] = 12;", .{cal});
    try e.line("{s}[0] -= 1;", .{cal});
    e.indent -= 1;
    try e.line("}}", .{});
    e.indent -= 1;
    try e.line("}}", .{});
    try e.line("ui.text(c, c.print(\"{{s}} {{d}}\", .{{ tsxMonthName({s}[1]), {s}[0] }}), .{{ .size = 13, .weight = .semibold }});", .{ cal, cal });
    try e.line("if (kit.iconButton(c, \"chevron.right\", .{{ .size = .sm }}).clicked) {{", .{});
    e.indent += 1;
    try e.line("{s}[1] += 1;", .{cal});
    try e.line("if ({s}[1] > 12) {{", .{cal});
    e.indent += 1;
    try e.line("{s}[1] = 1;", .{cal});
    try e.line("{s}[0] += 1;", .{cal});
    e.indent -= 1;
    try e.line("}}", .{});
    e.indent -= 1;
    try e.line("}}", .{});
    // The head is closed here, not by a `defer`: what follows is a sibling,
    // and a `defer` would run only at the end of the enclosing block, nesting
    // the weekday row and the grid inside the title row.
    try e.line("{s}.end();", .{head});
    // The seven weekday initials, then six weeks under them, so a month that
    // starts on a Saturday keeps its columns.
    try e.line("const {s}: []const []const u8 = &.{{ \"S\", \"M\", \"T\", \"W\", \"T\", \"F\", \"S\" }};", .{names});
    try e.line("const {s} = ui.div(c).row().gap(2);", .{weekday});
    // closed below, so what follows is a sibling, not a child
    try e.line("for ({s}) |abbr| {{", .{names});
    e.indent += 1;
    const initial = try e.tempName("d");
    try e.line("const {s} = ui.div(c).size(30, 20).itemsCenter().justifyCenter();", .{initial});
    try e.line("defer {s}.end();", .{initial});
    try e.line("ui.text(c, abbr, .{{ .size = 11, .color = c.theme.muted }});", .{});
    e.indent -= 1;
    try e.line("}}", .{});
    try e.line("{s}.end();", .{weekday});
    try e.line("const {s} = tsxFirstWeekday({s}[0], {s}[1]);", .{ first, cal, cal });
    try e.line("const {s} = ui.div(c).column().gap(2);", .{grid});
    // closed below, so what follows is a sibling, not a child
    try e.line("for (0..6) |row| {{", .{});
    e.indent += 1;
    try e.line("const {s} = ui.div(c).row().gap(2);", .{week});
    try e.line("defer {s}.end();", .{week});
    try e.line("for (0..7) |col| {{", .{});
    e.indent += 1;
    // The cell's date, counted out from the first of the month: a day of the
    // month either side keeps its place, and is not drawn.
    try e.line("const {s} = tsxAddDays({s}[0], {s}[1], 1, @as(i32, @intCast(row * 7 + col)) - {s});", .{ day, cal, cal, first });
    try e.line("if ({s}[0] != {s}[0] or {s}[1] != {s}[1]) {{", .{ day, cal, day, cal });
    e.indent += 1;
    try e.line("ui.div(c).grow().h(26).end();", .{});
    try e.line("continue;", .{});
    e.indent -= 1;
    try e.line("}}", .{});
    // The day the signal holds is tinted; a press writes the cell's date.
    try e.line("const {s} = {s}[0] == {s}[0] and {s}[1] == {s}[1] and {s}[2] == {s}[2];", .{ on, day, at, day, at, day, at });
    try e.line("const {s} = ui.div(c).size(30, 26).itemsCenter().justifyCenter().rounded(6).bg(if ({s}) c.theme.accent else c.theme.surface.alpha(0)).hover(c.theme.surface_hover);", .{ cell, on });
    try e.line("defer {s}.end();", .{cell});
    try e.line("ui.text(c, c.print(\"{{d}}\", .{{ {s}[2] }}), .{{ .size = 12, .tabular = true, .color = if ({s}) c.theme.accent_text else c.theme.text }});", .{ day, on });
    try e.line("if ({s}.clicked()) {{", .{cell});
    e.indent += 1;
    const written = try std.fmt.allocPrint(e.x.a, "c.print(\"{{d:0>4}}-{{d:0>2}}-{{d:0>2}}\", .{{ @as(u32, @intCast({s}[0])), @as(u32, @intCast({s}[1])), @as(u32, @intCast({s}[2])) }})", .{ day, day, day });
    try e.line("{s};", .{try emit.signalWrite(e.x.a, s, written)});
    if (close) |shut| try e.line("{s};", .{shut});
    e.indent -= 1;
    try e.line("}}", .{});
    e.indent -= 1;
    try e.line("}}", .{});
    e.indent -= 1;
    try e.line("}}", .{});
    // The grid and the panel are closed once the six weeks are drawn: inside
    // the loop they would be popped on the first one.
    try e.line("{s}.end();", .{grid});
    try e.line("{s}.end();", .{panel});
}

/// The string signal a `<Calendar>` or a `<DatePicker>` holds its day in. A
/// day is a string, so the signal is one, and a `TextField`'s buffer — a
/// `ui.TextBuffer`, not the `[]const u8` these write — is refused by name.
fn daySignal(e: *emit.Emit, j: *ast.Jsx) diag.Error!*emit.Signal {
    return valueSignal(e, j, "2026-11-28");
}

/// The string signal a `<TimeField>` holds its time in: `"09:30"`.
fn timeSignal(e: *emit.Emit, j: *ast.Jsx) diag.Error!*emit.Signal {
    return valueSignal(e, j, "09:30");
}

/// The string signal one of the three is bound to, or a refusal by name.
fn valueSignal(e: *emit.Emit, j: *ast.Jsx, sample: []const u8) diag.Error!*emit.Signal {
    const s = try controls.boundSignal(e, j, "value", .string);
    if (s.text_buffer) return e.x.fail(j.line, "'{s}' is a TextField's buffer: a <{s}>'s value is a string signal of its own, signal(\"{s}\")", .{ s.name, j.name, sample });
    return s;
}

/// Whether the view holds a date element, read from the tree before its
/// preamble is written: the maths a grid needs goes there, and a file
/// without one generates the Zig it did before there were any.
pub fn scan(e: *emit.Emit, prog: *ast.Program) diag.Error!void {
    for (prog.components) |c| try scanStmt(e, c.body);
}

fn scanStmt(e: *emit.Emit, s: *ast.Stmt) diag.Error!void {
    switch (s.kind) {
        .block => |stmts| for (stmts) |st| try scanStmt(e, st),
        .const_, .let_ => |d| if (d.value) |v| try scanExpr(e, v),
        .expr => |ex| try scanExpr(e, ex),
        .if_ => |i| {
            try scanExpr(e, i.cond);
            try scanStmt(e, i.then);
            if (i.els) |el| try scanStmt(e, el);
        },
        .for_of => |f| {
            try scanExpr(e, f.iter);
            try scanStmt(e, f.body);
        },
        .while_ => |w| {
            try scanExpr(e, w.cond);
            try scanStmt(e, w.body);
        },
        .switch_ => |sw| {
            try scanExpr(e, sw.expr);
            for (sw.cases) |case| try scanStmt(e, case.body);
        },
        .return_ => |v| if (v) |ex| try scanExpr(e, ex),
        .fn_ => |f| try scanStmt(e, f.body),
        .empty => {},
    }
}

fn scanExpr(e: *emit.Emit, ex: *ast.Expr) diag.Error!void {
    switch (ex.kind) {
        .jsx => |j| {
            if (emit.eq(j.name, "Calendar") or emit.eq(j.name, "DatePicker") or emit.eq(j.name, "TimeField")) e.uses_date = true;
            for (j.props) |p| if (p.value) |v| try scanExpr(e, v);
            for (j.children) |child| switch (child) {
                .expr => |v| try scanExpr(e, v),
                .element => |el| {
                    var inner = ast.Expr{ .kind = .{ .jsx = el }, .line = el.line };
                    try scanExpr(e, &inner);
                },
                .text => {},
            };
        },
        .template => |parts| for (parts) |p| switch (p) {
            .expr => |v| try scanExpr(e, v),
            .text => {},
        },
        .member => |m| try scanExpr(e, m.obj),
        .index => |i| {
            try scanExpr(e, i.obj);
            try scanExpr(e, i.idx);
        },
        .call => |c| {
            try scanExpr(e, c.callee);
            for (c.args) |a| try scanExpr(e, a);
        },
        .unary => |u| try scanExpr(e, u.val),
        .binary => |b| {
            try scanExpr(e, b.l);
            try scanExpr(e, b.r);
        },
        .ternary => |t| {
            try scanExpr(e, t.cond);
            try scanExpr(e, t.t);
            try scanExpr(e, t.f);
        },
        .assign => |a| {
            try scanExpr(e, a.target);
            try scanExpr(e, a.value);
        },
        .arrow => |ar| try scanStmt(e, ar.body),
        .array => |items| for (items) |item| switch (item) {
            .expr => |v| try scanExpr(e, v),
            .spread => |v| try scanExpr(e, v),
        },
        .object => |o| {
            for (o.fields) |f| try scanExpr(e, f.value);
            if (o.spread) |sp| try scanExpr(e, sp);
        },
        .number, .decimal, .string, .boolean, .ident, .null => {},
    }
}

/// The date maths a grid needs: parsing, the days in a month, the weekday a
/// month starts on, adding days, and a month's name. Written into the
/// preamble only when a date element is used.
pub fn helpers(e: *emit.Emit) diag.Error!void {
    try e.line("/// A day's year, month and day, from the \"2026-11-28\" a date signal", .{});
    try e.line("/// holds: day 0 of January 1970 when it is not one, a day no grid", .{});
    try e.line("/// tints, and the month such a grid starts at.", .{});
    try e.line("fn tsxDate(v: []const u8) [3]i32 {{", .{});
    try e.line("    if (v.len != 10 or v[4] != '-' or v[7] != '-') return .{{ 1970, 1, 0 }};", .{});
    try e.line("    const y = std.fmt.parseInt(i32, v[0..4], 10) catch return .{{ 1970, 1, 0 }};", .{});
    try e.line("    const m = std.fmt.parseInt(i32, v[5..7], 10) catch return .{{ 1970, 1, 0 }};", .{});
    try e.line("    const d = std.fmt.parseInt(i32, v[8..10], 10) catch return .{{ 1970, 1, 0 }};", .{});
    try e.line("    if (m < 1 or m > 12 or d < 1 or d > 31) return .{{ 1970, 1, 0 }};", .{});
    try e.line("    return .{{ y, m, d }};", .{});
    try e.line("}}", .{});
    try e.line("", .{});
    try e.line("/// The hour and minute a \"09:30\" holds: 00:00 when it is not a time.", .{});
    try e.line("fn tsxTime(v: []const u8) [2]i32 {{", .{});
    try e.line("    if (v.len != 5 or v[2] != ':') return .{{ 0, 0 }};", .{});
    try e.line("    const h = std.fmt.parseInt(i32, v[0..2], 10) catch return .{{ 0, 0 }};", .{});
    try e.line("    const m = std.fmt.parseInt(i32, v[3..5], 10) catch return .{{ 0, 0 }};", .{});
    try e.line("    if (h > 23 or m > 59) return .{{ 0, 0 }};", .{});
    try e.line("    return .{{ h, m }};", .{});
    try e.line("}}", .{});
    try e.line("", .{});
    try e.line("/// How many days a month has, February's 29 in a leap year.", .{});
    try e.line("fn tsxDaysIn(y: i32, m: i32) i32 {{", .{});
    try e.line("    return switch (m) {{", .{});
    try e.line("        1, 3, 5, 7, 8, 10, 12 => 31,", .{});
    try e.line("        4, 6, 9, 11 => 30,", .{});
    try e.line("        2 => if ((@mod(y, 4) == 0 and @mod(y, 100) != 0) or @mod(y, 400) == 0) 29 else 28,", .{});
    try e.line("        else => 30,", .{});
    try e.line("    }};", .{});
    try e.line("}}", .{});
    try e.line("", .{});
    try e.line("/// The weekday a month's first day falls on, 0 being Sunday, by Zeller's", .{});
    try e.line("/// congruence: January and February are the 13th and 14th months of the", .{});
    try e.line("/// year before.", .{});
    try e.line("fn tsxFirstWeekday(y: i32, m: i32) i32 {{", .{});
    try e.line("    const mm = if (m < 3) m + 12 else m;", .{});
    try e.line("    const yy = if (m < 3) y - 1 else y;", .{});
    try e.line("    const k = @mod(yy, 100);", .{});
    try e.line("    const j = @divFloor(yy, 100);", .{});
    try e.line("    // Zeller's `h` counts 0 as Saturday: six on brings Sunday back to 0.", .{});
    try e.line("    const h = @mod(1 + @divFloor(13 * (mm + 1), 5) + k + @divFloor(k, 4) + @divFloor(j, 4) + 5 * j, 7);", .{});
    try e.line("    return @mod(h + 6, 7);", .{});
    try e.line("}}", .{});
    try e.line("", .{});
    try e.line("/// The year, month and day `n` days on from a day: `n` may be before it,", .{});
    try e.line("/// as a month grid's first cells are.", .{});
    try e.line("fn tsxAddDays(y: i32, m: i32, d: i32, n: i32) [3]i32 {{", .{});
    try e.line("    var yy = y;", .{});
    try e.line("    var mm = m;", .{});
    try e.line("    var dd = d + n;", .{});
    try e.line("    while (dd < 1) {{", .{});
    try e.line("        mm -= 1;", .{});
    try e.line("        if (mm < 1) {{", .{});
    try e.line("            mm = 12;", .{});
    try e.line("            yy -= 1;", .{});
    try e.line("        }}", .{});
    try e.line("        dd += tsxDaysIn(yy, mm);", .{});
    try e.line("    }}", .{});
    try e.line("    while (dd > tsxDaysIn(yy, mm)) {{", .{});
    try e.line("        dd -= tsxDaysIn(yy, mm);", .{});
    try e.line("        mm += 1;", .{});
    try e.line("        if (mm > 12) {{", .{});
    try e.line("            mm = 1;", .{});
    try e.line("            yy += 1;", .{});
    try e.line("        }}", .{});
    try e.line("    }}", .{});
    try e.line("    return .{{ yy, mm, dd }};", .{});
    try e.line("}}", .{});
    try e.line("", .{});
    try e.line("/// A month's name, 1 to 12: \"\" for a month that is not one.", .{});
    try e.line("fn tsxMonthName(m: i32) []const u8 {{", .{});
    try e.line("    const names = [_][]const u8{{", .{});
    try e.line("        \"January\",  \"February\", \"March\",     \"April\",   \"May\",      \"June\",", .{});
    try e.line("        \"July\",     \"August\",   \"September\", \"October\", \"November\", \"December\",", .{});
    try e.line("    }};", .{});
    try e.line("    if (m < 1 or m > 12) return \"\";", .{});
    try e.line("    return names[@intCast(m - 1)];", .{});
    try e.line("}}", .{});
    try e.line("", .{});
}
