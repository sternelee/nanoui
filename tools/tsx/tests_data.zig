//! The data elements' own tests: what a `DataTable` writes — the heading over
//! its rows, a cell per column drawing the field it names, and the place a
//! press reports — and what a `ColorPicker` draws and writes: its swatches and
//! the hex a press puts in the signal. And, one test each, what the two refuse
//! by name, at the line they are written on.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");

const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

const dt_head = "import { signal, DataTable } from \"nanoui\";\n";
const cp_head = "import { signal, ColorPicker } from \"nanoui\";\n";

/// The record a `<DataTable>` draws, in these tests.
const task_iface = "interface Task { title: string; owner: string; estimate: number }\n";

/// Where a piece of the output starts, for the order of two of them.
fn at(out: []const u8, needle: []const u8) usize {
    return std.mem.indexOf(u8, out, needle).?;
}

/// How many times a piece of the output is written.
fn times(out: []const u8, needle: []const u8) usize {
    var n: usize = 0;
    var from: usize = 0;
    while (std.mem.indexOfPos(u8, out, from, needle)) |found| {
        n += 1;
        from = found + needle.len;
    }
    return n;
}

test "a DataTable draws a heading of its columns' words, and a cell per column" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, dt_head ++ task_iface ++
        "function App() {\n" ++
        "  const tasks = signal<Task[]>([]);\n" ++
        "  return <DataTable rows={tasks()} columns={[{ key: \"title\", label: \"Task\", width: 2 }, { key: \"owner\", label: \"Owner\" }]} />;\n" ++
        "}\n", "test.tsx");
    // The table's own box, read as a list of rows.
    try testing.expect(has(out, ".column().wFull().border(c.theme.border).rounded(8).clip();"));
    try testing.expect(has(out, ".{ .role = .list }"));
    // The heading: a row of the table, its words dimmed and medium.
    try testing.expect(has(out, ".{ .role = .row, .header = true }"));
    try testing.expect(has(out, "ui.text(c, tsxStr(c, \"Task\"), .{ .weight = .medium, .color = c.theme.muted });"));
    try testing.expect(has(out, "ui.text(c, tsxStr(c, \"Owner\"), .{ .weight = .medium, .color = c.theme.muted });"));
    // A cell per column under it, drawing the field the column names — the
    // title, and the owner beside it.
    try testing.expect(has(out, ".title), .{});"));
    try testing.expect(has(out, ".owner), .{});"));
    try testing.expectEqual(@as(usize, 4), times(out, ".{ .role = .group }"));
    // A column's width is the share of the row it grows by: the title's cell
    // takes two, in the heading and in the rows, and the owner's takes one.
    try testing.expectEqual(@as(usize, 2), times(out, ".style.grow = 2;"));
    try testing.expect(has(out, "c.node("));
    // The heading's line comes after its cells, and the rows after that.
    try testing.expect(at(out, "tsxStr(c, \"Owner\")") < at(out, "ui.divider(c);"));
    try testing.expect(at(out, ".header = true") < at(out, "for (s.tasks) |"));
    // Nothing reports a press: the rows are not controls.
    try testing.expect(!has(out, ".control()"));
}

test "a DataTable refuses a column that names a field its record has not" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, dt_head ++ task_iface ++
        "function App() {\n" ++
        "  const tasks = signal<Task[]>([]);\n" ++
        "  return <DataTable rows={tasks()} columns={[{ key: \"title\", label: \"Task\" }, { key: \"autor\", label: \"Owner\" }]} />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'autor' is not a field of Task: a column's key names one"));
    // At the column's own line, where the name is written.
    try testing.expectEqual(@as(u32, 5), x.line);
    // A name that is not the record's is refused however it is spelled: a
    // field the record has is not, and one it nearly has is not either.
    try testing.expectError(error.Syntax, compiler.compile(&x, dt_head ++ task_iface ++
        "function App() {\n" ++
        "  const tasks = signal<Task[]>([]);\n" ++
        "  return <DataTable rows={tasks()} columns={[{ key: \"Title\", label: \"Task\" }]} />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'Title' is not a field of Task"));
}

test "a DataTable reports a row's place in the list, and lights the row it is over" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, dt_head ++ task_iface ++
        "function App() {\n" ++
        "  const tasks = signal<Task[]>([]);\n" ++
        "  const picked = signal(0);\n" ++
        "  return <DataTable rows={tasks()} columns={[{ key: \"title\", label: \"Task\" }]} onRow={(i) => picked.set(i)} />;\n" ++
        "}\n", "test.tsx");
    // The loop counts the list, so the index is the record's place in it.
    try testing.expect(has(out, "for (s.tasks, 0..) |"));
    // That place, as the number a signal holds, is what the handler writes.
    try testing.expect(has(out, "s.picked = @as(i32, @intCast(at"));
    // A row that reports a press takes the pointer, and lights under it.
    try testing.expect(has(out, ".control().hover(c.theme.surface_hover);"));
    try testing.expect(has(out, ".clicked()) {"));
    // A handler that never reads the index does not leave `at` unread.
    const ignored = try compiler.compile(&x, dt_head ++ task_iface ++
        "function App() {\n" ++
        "  const tasks = signal<Task[]>([]);\n" ++
        "  const picked = signal(0);\n" ++
        "  return <DataTable rows={tasks()} columns={[{ key: \"title\", label: \"Task\" }]} onRow={(i) => picked.set(7)} />;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(ignored, "_ = at"));
}

test "a ColorPicker is the theme's colours and a palette, the value ringed" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, cp_head ++
        "function App() {\n" ++
        "  const tint = signal(\"#0a84ff\");\n" ++
        "  return <ColorPicker value={tint()} />;\n" ++
        "}\n", "test.tsx");
    // A swatch per colour: the theme's ten, whose hex is taken from the colour
    // the frame reads.
    try testing.expect(has(out, "const swatches = [_]struct { col: ui.Color, hex: []const u8 }{"));
    try testing.expect(has(out, ".{ .col = c.theme.accent, .hex = Hex.of(c, c.theme.accent) },"));
    try testing.expect(has(out, ".{ .col = c.theme.success, .hex = Hex.of(c, c.theme.success) },"));
    try testing.expect(has(out, "return f.print(\"#{x:0>2}{x:0>2}{x:0>2}\""));
    // Then the eight hues, whose hex is known here.
    try testing.expect(has(out, ".{ .col = ui.Color.hex(0xff3b30), .hex = \"#ff3b30\" },"));
    try testing.expect(has(out, ".{ .col = ui.Color.hex(0xbf5af2), .hex = \"#bf5af2\" },"));
    try testing.expectEqual(@as(usize, 18), times(out, ".{ .col = "));
    // Each is an 18 by 18 square with rounded corners, as wide as the row.
    try testing.expect(has(out, ".row().gap(6).itemsCenter();"));
    try testing.expect(has(out, ".size(18, 18).rounded(5).bg("));
    // The colour the signal holds is the ringed one.
    try testing.expect(has(out, "std.mem.eql(u8, s.tint, "));
    try testing.expect(has(out, ".border(c.theme.text).borderW(2);"));
    // A press writes that swatch's hex into the string signal, which owns it.
    try testing.expect(has(out, ".clicked()) s.setTint("));
}

test "a ColorPicker refuses a value that is not a string signal" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, cp_head ++
        "function App() {\n" ++
        "  const loudness = signal(3);\n" ++
        "  return <ColorPicker value={loudness()} />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'loudness' holds a number: <ColorPicker>'s value is a string"));
    // A value that is not the signal itself says how it is written.
    try testing.expectError(error.Syntax, compiler.compile(&x, cp_head ++
        "function App() {\n" ++
        "  const tint = signal(\"#0a84ff\");\n" ++
        "  return <ColorPicker value={tint} />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "<ColorPicker>'s value is the signal it edits: value={name()}"));
    // And there must be one at all.
    try testing.expectError(error.Syntax, compiler.compile(&x, cp_head ++
        "function App() {\n" ++
        "  return <ColorPicker />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "<ColorPicker> needs value={signal()}: the signal it edits"));
}

test "a DataTable refuses rows that are not a list of records" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const columns = " columns={[{ key: \"title\", label: \"Task\" }]}";
    // A signal of numbers is not a list of records.
    try testing.expectError(error.Syntax, compiler.compile(&x, dt_head ++ task_iface ++
        "function App() {\n" ++
        "  const count = signal(3);\n" ++
        "  return <DataTable rows={count()}" ++ columns ++ " />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <DataTable>'s rows are a list of records, not a number: rows={tasks()}"));
    // Nor is a list of strings.
    try testing.expectError(error.Syntax, compiler.compile(&x, dt_head ++ task_iface ++
        "function App() {\n" ++
        "  const names = signal<string[]>([]);\n" ++
        "  return <DataTable rows={names()}" ++ columns ++ " />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <DataTable>'s rows are a list of records, not a list of string"));
    // Nor a record that names no interface of the file.
    try testing.expectError(error.Syntax, compiler.compile(&x, dt_head ++
        "function App() {\n" ++
        "  const names = signal<string[]>([]);\n" ++
        "  return <DataTable rows={names()}" ++ columns ++ " />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <DataTable>'s rows are a list of records, not a list of string"));
    // And the prop is needed.
    try testing.expectError(error.Syntax, compiler.compile(&x, dt_head ++ task_iface ++
        "function App() {\n" ++
        "  return <DataTable columns={[]} />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <DataTable> needs rows={tasks()}: the records it draws"));
}

test "a DataTable refuses a column without key or label, and a column that is not one" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const app = dt_head ++ task_iface ++ "function App() {\n  const tasks = signal<Task[]>([]);\n  return ";
    // The field is what a cell draws: a column without one draws nothing.
    try testing.expectError(error.Syntax, compiler.compile(&x, app ++
        "<DataTable rows={tasks()} columns={[{ label: \"Task\" }]} />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a column needs key: the field of Task its cells draw"));
    // The words over the cells are needed too.
    try testing.expectError(error.Syntax, compiler.compile(&x, app ++
        "<DataTable rows={tasks()} columns={[{ key: \"title\" }]} />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a column needs label: the words over its cells"));
    // A column is an object literal, and its fields are the three it has.
    try testing.expectError(error.Syntax, compiler.compile(&x, app ++
        "<DataTable rows={tasks()} columns={[\"title\"]} />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <DataTable>'s columns are written out: columns={[{ key: \"title\", label: \"Task\" }]}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, app ++
        "<DataTable rows={tasks()} columns={[{ key: \"title\", label: \"Task\", widht: 2 }]} />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'widht' is not a column's field: key, label or width"));
    // A key that is not the name of a field says so too, and so does a width
    // that is not a number.
    try testing.expectError(error.Syntax, compiler.compile(&x, app ++
        "<DataTable rows={tasks()} columns={[{ key: title, label: \"Task\" }]} />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a column's key is the name of a field of Task: key: \"title\""));
    try testing.expectError(error.Syntax, compiler.compile(&x, app ++
        "<DataTable rows={tasks()} columns={[{ key: \"title\", label: \"Task\", width: \"2\" }]} />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a column's width is a number: the share of the row it takes, width: 2"));
}

test "a DataTable's columns are written where they are, not named elsewhere" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    // A list a signal holds is a value, and a column is only known here: it
    // is the names of fields the record is read by.
    try testing.expectError(error.Syntax, compiler.compile(&x, dt_head ++ task_iface ++
        "function App() {\n" ++
        "  const tasks = signal<Task[]>([]);\n" ++
        "  const cols = signal<string[]>([]);\n" ++
        "  return <DataTable rows={tasks()} columns={cols()} />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <DataTable>'s columns are written out"));
    // Nor is one written `class`: it is not a box.
    try testing.expectError(error.Syntax, compiler.compile(&x, dt_head ++ task_iface ++
        "function App() {\n" ++
        "  const tasks = signal<Task[]>([]);\n" ++
        "  return <DataTable class=\"w-full\" rows={tasks()} columns={[{ key: \"title\", label: \"Task\" }]} />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <DataTable>: it lays out the records it is given: say rows={tasks()} instead"));
}

test "a DataTable is empty, and takes the three props it has" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    // What is written in it is not drawn: it draws its own rows.
    try testing.expectError(error.Syntax, compiler.compile(&x, dt_head ++ task_iface ++
        "function App() {\n" ++
        "  const tasks = signal<Task[]>([]);\n" ++
        "  return <DataTable rows={tasks()} columns={[{ key: \"title\", label: \"Task\" }]}>rows</DataTable>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <DataTable> is empty: it draws its own rows"));
    // A prop it has not is refused by name, at its line.
    try testing.expectError(error.Syntax, compiler.compile(&x, dt_head ++ task_iface ++
        "function App() {\n" ++
        "  const tasks = signal<Task[]>([]);\n" ++
        "  return <DataTable rows={tasks()} columns={[{ key: \"title\", label: \"Task\" }]} sortable />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "<DataTable> takes rows, columns and onRow"));
    try testing.expectEqual(@as(u32, 5), x.line);
    // A press is a function: written alone it names nothing to call.
    try testing.expectError(error.Syntax, compiler.compile(&x, dt_head ++ task_iface ++
        "function App() {\n" ++
        "  const tasks = signal<Task[]>([]);\n" ++
        "  return <DataTable rows={tasks()} columns={[{ key: \"title\", label: \"Task\" }]} onRow />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <DataTable>'s onRow is a function: onRow={(i) => …}"));
}

test "a ColorPicker is empty, and takes the one prop it has" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const app = cp_head ++ "function App() {\n  const tint = signal(\"#0a84ff\");\n  return ";
    // It draws its own swatches: what is written in it is not drawn.
    try testing.expectError(error.Syntax, compiler.compile(&x, app ++
        "<ColorPicker value={tint()}>tint</ColorPicker>;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <ColorPicker> is empty: it draws its own swatches"));
    // It is not a box either.
    try testing.expectError(error.Syntax, compiler.compile(&x, app ++
        "<ColorPicker value={tint()} class=\"row\" />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <ColorPicker>: it draws its own swatches: say value={tint()} instead"));
    // And a colour space of its own is not a prop it takes.
    try testing.expectError(error.Syntax, compiler.compile(&x, app ++
        "<ColorPicker value={tint()} mode=\"hsv\" />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "<ColorPicker> takes value"));
    try testing.expectEqual(@as(u32, 4), x.line);
}

test "a Plot is the numbers it is given, drawn by kit" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { Column, Plot } from \"nanoui\";\n";
    const line = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><Plot values={[0.2, 0.7, 0.4]} height={90} /></Column>;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(line, "kit.plot(c, &.{ .{ .values = &.{ 0.2, 0.7, 0.4 } } }, .{ .height = 90 });"));
    const bars = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><Plot values={[3, 7]} kind=\"bars\" max={10} grid={2} labels={false} /></Column>;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(bars, ".kind = .bars"));
    try testing.expect(has(bars, ".max = 10"));
    try testing.expect(has(bars, ".grid = 2"));
    try testing.expect(has(bars, ".labels = false"));
    // Refusals: no values, a value that is not a number, a kind that is not one.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><Plot height={90} /></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <Plot> needs values="));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><Plot values={[\"a\"]} /></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <Plot>'s values are numbers"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><Plot values={[1]} kind=\"pie\" /></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'pie' is not a kind: line, area, bars or dot"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><Plot values={[1]}>x</Plot></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "is empty: it draws the series it is given"));
}

test "a DiffView is the lines between two texts, drawn by kit" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { signal, Column, DiffView } from \"nanoui\";\n";
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const before = signal(\"a\");\n" ++
        "  const after = signal(\"b\");\n" ++
        "  return <Column><DiffView old={before()} new={after()} height={160} numbers={false} /></Column>;\n" ++
        "}\n", "test.tsx");
    // The rows are the frame's, and the widget draws them.
    try testing.expect(has(out, "const rows"));
    try testing.expect(has(out, "kit.diff.lines(c.alloc(), s.before, s.after) catch &.{};"));
    try testing.expect(has(out, "kit.diff.view(c, rows"));
    try testing.expect(has(out, ".height = .{ .px = 160 }"));
    try testing.expect(has(out, ".numbers = false"));
    // Both texts are needed, and both are text.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><DiffView old=\"a\" /></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <DiffView> needs new={new()}: the text after"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const n = signal(0);\n" ++
        "  return <Column><DiffView old={n()} new=\"b\" /></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "old is text, not a number"));
    // One column is what it draws.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><DiffView old=\"a\" new=\"b\" split={true} /></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "split={true} is not drawn yet"));
}
