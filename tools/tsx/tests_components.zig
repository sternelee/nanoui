//! The components' own tests: what a `Tree`, a `Table` and a `Command` write —
//! the boxes they are made of, the roles a screen reader reads, the flag a tree
//! item keeps, the line under a row, the rows a command filters — and what each
//! refuses, by name, at the prop's line.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");

const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

const tree_head = "import { signal, Tree, TreeItem } from \"nanoui\";\n";
const table_head = "import { signal, Table, TableRow, TableCell } from \"nanoui\";\n";
const command_head = "import { signal, Command } from \"nanoui\";\n";

/// Where a piece of the output starts, for the order of two of them.
fn at(out: []const u8, needle: []const u8) usize {
    return std.mem.indexOf(u8, out, needle).?;
}

test "a Tree is a column of its rows, with its class's calls" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, tree_head ++
        "function App() {\n" ++
        "  return <Tree class=\"p-2\"><TreeItem label=\"src\" /></Tree>;\n" ++
        "}", "test.tsx");
    // A column, and one point between its rows: as close as a tree stacks.
    try testing.expect(has(out, "const d1 = ui.div(c).column().gap(1).p(8);"));
    // A row of the tree, named by its label, for a screen reader.
    try testing.expect(has(out, "ui.access.describe(c, d3.index, .{ .role = .row, .label = \"src\" });"));
    try testing.expect(has(out, "ui.text(c, tsxStr(c, \"src\"), .{});"));
    // Nothing under it: no chevron, and no flag to keep.
    try testing.expect(!has(out, "chevron"));
    try testing.expect(!has(out, "c.state("));
}

test "a TreeItem keeps a flag of its own, keyed by its place in the tree" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, tree_head ++
        "function App() {\n" ++
        "  return <TreeItem label=\"src\" icon=\"folder\"><TreeItem label=\"main.zig\" /></TreeItem>;\n" ++
        "}", "test.tsx");
    // Its own flag, under a key of its own: `c.state` keys on the box that
    // follows it, so two items of one tree never share one.
    try testing.expect(has(out, "const open1 = c.state(bool, \"tree_open\");"));
    try testing.expect(at(out, "const open1 = c.state(bool, \"tree_open\");") < at(out, "const d2 = ui.div(c).column();"));
    // A press on the row flips it.
    try testing.expect(has(out, "if (d3.clicked()) open1.* = !open1.*;"));
    // The chevron turns with it, and the icon names the item.
    try testing.expect(has(out, "ui.icon(c, if (open1.*) \"chevron.down\" else \"chevron.right\", .{ .size = 12, .color = c.theme.muted });"));
    try testing.expect(has(out, "ui.icon(c, \"folder\", .{ .size = 14 });"));
}

test "a TreeItem's open signal is written back, and keeps no flag" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, tree_head ++
        "function App() {\n" ++
        "  const open = signal(true);\n" ++
        "  return <TreeItem label=\"src\" open={open()}>kid</TreeItem>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "if (d2.clicked()) s.open = !s.open;"));
    try testing.expect(!has(out, "tree_open"));
    try testing.expect(!has(out, "c.state("));
}

test "a TreeItem's children are indented under it, and drawn only while it is open" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, tree_head ++
        "function App() {\n" ++
        "  const open = signal(true);\n" ++
        "  return <TreeItem label=\"src\" open={open()}>kid</TreeItem>;\n" ++
        "}", "test.tsx");
    // The row, then what is in it: a column of its own, indented, under `if`.
    try testing.expect(has(out, "        if (s.open) {\n" ++
        "            {\n" ++
        "                const d3 = ui.div(c).column().pl(14);\n" ++
        "                defer d3.end();\n" ++
        "                ui.text(c, tsxStr(c, \"kid\"), .{});\n" ++
        "            }\n" ++
        "        }\n"));
}

test "a selected TreeItem is tinted, and read as chosen" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, tree_head ++
        "function App() {\n" ++
        "  const open = signal(\"main\");\n" ++
        "  return <TreeItem label=\"main.zig\" selected={open() === \"main\"} />;\n" ++
        "}", "test.tsx");
    // The row is a `var`, since its look changes once it is built.
    try testing.expect(has(out, "var d2 = ui.div(c).row().itemsCenter().gap(1).rounded(4);"));
    try testing.expect(has(out, "if ((std.mem.eql(u8, s.open, \"main\"))) d2 = d2.bg(c.theme.track);"));
    try testing.expect(has(out, ".{ .role = .row, .label = \"main.zig\", .selected = (std.mem.eql(u8, s.open, \"main\")) }"));
    // A selected row with nothing under it still has no chevron.
    try testing.expect(!has(out, "chevron"));
}

test "a Table is a bordered, rounded, clipped column of rows" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, table_head ++
        "function App() {\n" ++
        "  return <Table><TableRow><TableCell>Name</TableCell></TableRow></Table>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "const d1 = ui.div(c).column().wFull().border(c.theme.border).rounded(8).clip();"));
    try testing.expect(has(out, "ui.access.describe(c, d1.index, .{ .role = .list });"));
}

test "a TableRow is a row of cells with a line under it" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, table_head ++
        "function App() {\n" ++
        "  return <Table><TableRow><TableCell>Name</TableCell><TableCell>Owner</TableCell></TableRow></Table>;\n" ++
        "}", "test.tsx");
    // A column around the row, so the line under it is a leaf of the column's.
    try testing.expect(has(out, "const d2 = ui.div(c).column();"));
    try testing.expect(has(out, "const d3 = ui.div(c).row().wFull().itemsCenter().px(3).py(2).gap(3);"));
    try testing.expect(has(out, "ui.access.describe(c, d3.index, .{ .role = .row });"));
    // The line comes after the cells, and inside the column.
    try testing.expect(at(out, "tsxStr(c, \"Owner\")") < at(out, "            ui.divider(c);\n        }"));
}

test "a header TableRow reads as the heading, and dims the words of its cells" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, table_head ++
        "function App() {\n" ++
        "  return <Table><TableRow header><TableCell>Name</TableCell></TableRow><TableRow><TableCell>main.zig</TableCell></TableRow></Table>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "ui.access.describe(c, d3.index, .{ .role = .row, .header = true });"));
    try testing.expect(has(out, "ui.text(c, tsxStr(c, \"Name\"), .{ .weight = .medium, .color = c.theme.muted });"));
    // The row under it is not a heading: its cells keep the text they are given.
    try testing.expect(has(out, "ui.text(c, tsxStr(c, \"main.zig\"), .{});"));
}

test "a TableCell takes the room left, or the width it is given" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, table_head ++
        "function App() {\n" ++
        "  return <Table><TableRow><TableCell>Name</TableCell><TableCell width={120}>Owner</TableCell></TableRow></Table>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "const d4 = ui.div(c).grow();"));
    try testing.expect(has(out, "const d5 = ui.div(c).w(120);"));
    try testing.expect(has(out, "ui.access.describe(c, d4.index, .{ .role = .group });"));
}

test "a Command draws the field the signal edits, then the rows it filters" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, command_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  return <Command items={[\"Open file\", \"Save\", \"Quit\"]} value={q()} placeholder=\"Search…\" width={320} />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "const items1: []const []const u8 = &.{ \"Open file\", \"Save\", \"Quit\" };"));
    // The signal is the field's buffer, as a `TextField`'s is.
    try testing.expect(has(out, "q: ui.TextBuffer = .{},"));
    try testing.expect(has(out, "_ = ui.textField(c, &s.q, .{ .placeholder = \"Search…\", .width = .{ .px = 320 } });"));
    // What the field says, lowered once, and each item lowered against it.
    try testing.expect(has(out, "const query2 = tsxLower(c, s.q.text());"));
    try testing.expect(has(out, "for (items1, 0..) |item4, at5| {"));
    try testing.expect(has(out, "if (tsxIndexOf(tsxLower(c, item4), query2) < 0) continue;"));
    // Only what is drawn counts, and the list is as wide as the field.
    try testing.expect(has(out, "var shown3: usize = 0;"));
    try testing.expect(has(out, "shown3 += 1;"));
    try testing.expect(has(out, "const d6 = ui.div(c).column().rounded(8).border(c.theme.border).clip().w(320);"));
}

test "a Command reports the item's place in the whole list, not among the rows drawn" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, command_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  const picked = signal(0);\n" ++
        "  return <Command items={[\"Open file\", \"Save\"]} value={q()} onSelect={(i) => picked.set(i)} />;\n" ++
        "}", "test.tsx");
    // The loop counts the whole list (`0..`), and its index is what a press
    // reports, so a filtered list still names the item it started with.
    try testing.expect(has(out, "for (items1, 0..) |item4, at5| {"));
    try testing.expect(has(out, "ui.keyInt(c, @intCast(at5));"));
    try testing.expect(has(out, "            if (d7.clicked()) {\n" ++
        "                s.picked = @as(i32, @intCast(at5));\n" ++
        "            }\n"));
}

test "a Command says what it says when nothing matches" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const quiet = try compiler.compile(&x, command_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  return <Command items={[\"A\", \"B\"]} value={q()} />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(quiet, "if (shown3 == 0) ui.text(c, \"No results\", .{ .color = c.theme.muted });"));
    // Without a width, neither the field nor the list is sized.
    try testing.expect(has(quiet, "_ = ui.textField(c, &s.q, .{});"));
    try testing.expect(has(quiet, "const d6 = ui.div(c).column();"));
    const said = try compiler.compile(&x, command_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  return <Command items={[\"A\"]} value={q()} empty=\"Nothing found\" />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(said, "if (shown3 == 0) ui.text(c, \"Nothing found\", .{ .color = c.theme.muted });"));
}

test "a TreeItem refuses a class, a prop it doesn't take, and a selected that is not a bool" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, tree_head ++
        "function App() {\n" ++
        "  return <TreeItem label=\"src\" class=\"p-2\" />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <TreeItem>: say label=\"src\" instead"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, tree_head ++
        "function App() {\n" ++
        "  return <TreeItem label=\"src\" openn={true} />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "<TreeItem> takes label, icon, selected and open"));
    try testing.expectError(error.Syntax, compiler.compile(&x, tree_head ++
        "function App() {\n" ++
        "  return <TreeItem />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "<TreeItem> needs label=\"src\": what the row says"));
    try testing.expectError(error.Syntax, compiler.compile(&x, tree_head ++
        "function App() {\n" ++
        "  const n = signal(0);\n" ++
        "  return <TreeItem label=\"src\" selected={n()} />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "a <TreeItem>'s selected is on or off: selected={open() === \"main\"}"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, tree_head ++
        "function App() {\n" ++
        "  return <TreeItem label=\"src\" icon={1} />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "an icon's name is a string: icon=\"folder\""));
}

test "a Tree takes no props but its class" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, tree_head ++
        "function App() {\n" ++
        "  return <Tree label=\"Files\"><TreeItem label=\"src\" /></Tree>;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "<Tree> takes class"));
    try testing.expectEqual(@as(u32, 3), x.line);
}

test "a Table, its rows and its cells take their class and the props they name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, table_head ++
        "function App() {\n" ++
        "  return <Table pad={4}><TableRow><TableCell>a</TableCell></TableRow></Table>;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "<Table> takes class"));
    try testing.expectError(error.Syntax, compiler.compile(&x, table_head ++
        "function App() {\n" ++
        "  return <Table><TableRow size={2}><TableCell>a</TableCell></TableRow></Table>;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "<TableRow> takes class and header"));
    try testing.expectError(error.Syntax, compiler.compile(&x, table_head ++
        "function App() {\n" ++
        "  return <Table><TableRow><TableCell pad={2}>a</TableCell></TableRow></Table>;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "<TableCell> takes class and width"));
    // A heading is a flag, read where the class's text is: a value of the
    // frame's cannot dim the cells written in it.
    try testing.expectError(error.Syntax, compiler.compile(&x, table_head ++
        "function App() {\n" ++
        "  const on = signal(true);\n" ++
        "  return <Table><TableRow header={on()}><TableCell>a</TableCell></TableRow></Table>;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "a <TableRow>'s header is a flag: write header, or header={true}"));
}

test "a Command is empty, and takes no class" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, command_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  return <Command items={[\"A\"]} value={q()}>a row</Command>;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Command> is empty: it draws its own field and list"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, command_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  return <Command items={[\"A\"]} value={q()} class=\"p-2\" />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Command>: say width={320} instead"));
    try testing.expectError(error.Syntax, compiler.compile(&x, command_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  return <Command items={[\"A\"]} value={q()} placeholder=\"grep\" filter={true} />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "<Command> takes items, value, placeholder, width, onSelect and empty"));
}

test "a Command's items are an array of strings, and at least one" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, command_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  const n = signal(2);\n" ++
        "  return <Command items={n()} value={q()} />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Command>'s items are an array of strings: items={[\"Open file\", \"Save\"]}"));
    try testing.expectEqual(@as(u32, 5), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, command_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  return <Command items={[\"Open\", 2]} value={q()} />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Command>'s items are strings"));
    try testing.expectError(error.Syntax, compiler.compile(&x, command_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  return <Command items={[]} value={q()} />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Command> needs at least one item"));
}

test "a Command's value is a string signal its field edits" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, command_head ++
        "function App() {\n" ++
        "  return <Command items={[\"A\"]} value=\"a\" />;\n" ++
        "}", "test.tsx"));
    // What a `Command` binds is read before the view is written, as a
    // `TextField`'s is, so the box names it first.
    try testing.expect(has(x.msg, "a Command's value is the signal it edits: value={name()}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, command_head ++
        "function App() {\n" ++
        "  const n = signal(0);\n" ++
        "  return <Command items={[\"A\"]} value={n()} />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "'n' holds a number: <Command>'s value is a string"));
    // A string signal bound here is made the field's buffer, as a
    // `TextField`'s is: the search box edits it.
    const ok = try compiler.compile(&x, command_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  return <Command items={[\"A\"]} value={q()} />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(ok, "ui.textField(c, &s.q, .{"));
}

test "an element that is not one names the ones there are" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, tree_head ++
        "function App() {\n" ++
        "  return <Branch label=\"src\" />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "no component named 'Branch'"));
    try testing.expect(has(x.msg, "Command, Combobox, Carousel, Scroll, SafeArea, Toolbar, TitleBar, TextView, Link, HoverCard, OtpInput and AlertDialog"));
}

const combo_head = "import { signal, Combobox } from \"nanoui\";\n";

test "a Combobox is a field over a filtered list, its highlight in the context" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, combo_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  const at = signal(0);\n" ++
        "  return <Combobox items={[\"Ada\", \"Bob\"]} value={q()} placeholder=\"Assign\" width={220}\n" ++
        "                   onSelect={(i) => at.set(i)} />;\n" ++
        "}\n", "test.tsx");
    // The field, and the two flags the list keeps for itself: whether it
    // shows, and the highlight's place. Both are keyed by the node.
    try testing.expect(has(out, "const shows"));
    try testing.expect(has(out, "c.state(bool, \"combobox_open\")"));
    try testing.expect(has(out, "c.state(?kit.picker.Id, \"combobox_active\")"));
    try testing.expect(has(out, "ui.textField(c, &s.q, .{ .placeholder = \"Assign\", .width = .{ .px = 220 } })"));
    // The ids are the items' places in the whole list, so the highlight
    // follows its item as the list narrows.
    try testing.expect(has(out, "var ids"));
    try testing.expect(has(out, ".len]kit.picker.Id = undefined"));
    try testing.expect(has(out, "if (tsxIndexOf(tsxLower(c, item"));
    try testing.expect(has(out, "_ = kit.picker.reconcile(active"));
    // The keys, taken from the field so it does not also see them.
    try testing.expect(has(out, "if (kit.picker.keys(c, .{ .consume = true })) |intent"));
    try testing.expect(has(out, ".next => _ = kit.picker.step("));
    try testing.expect(has(out, ".previous => _ = kit.picker.step("));
    try testing.expect(has(out, ".dismiss => shows"));
    // Return takes the one the highlight is on: the text becomes its label,
    // the list shuts, and the handler is given its place in the whole list.
    try testing.expect(has(out, "s.q.set(items"));
    try testing.expect(has(out, "s.at = @as(i32, @intCast(id"));
}

test "a Combobox refuses what it cannot draw, by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, combo_head ++
        "function App() {\n" ++
        "  return <Combobox items={[\"A\"]} value=\"a\" />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a Combobox's value is the signal it edits: value={name()}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, combo_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  return <Combobox value={q()} />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "<Combobox> needs items={[\"a\", \"b\"]}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, combo_head ++
        "function App() {\n" ++
        "  const q = signal(\"\");\n" ++
        "  return <Combobox items={[\"A\"]} value={q()} open={true} />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "<Combobox> takes items, value, placeholder, width, onSelect and empty"));
}

test "a Progress is how far along, or a bar under way when it is not told" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { signal, Progress } from \"nanoui\";\n";
    const given = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const done = signal(0.4);\n" ++
        "  return <Progress value={done()} status=\"success\" height={8} width={240} />;\n" ++
        "}\n", "test.tsx");
    // A signal already a float is passed as it is; an `i32` is turned into one.
    try testing.expect(has(given, "kit.progress(c, @as(f32, s.done), .{ .status = .success, .height = 8, .width = .{ .px = 240 } });"));
    const count = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const n = signal(3);\n" ++
        "  return <Progress value={n()} />;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(count, "kit.progress(c, @as(f32, @floatFromInt(s.n)), .{});"));
    // No value at all is the bar for a task under way.
    const under = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Progress />;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(under, "kit.progress(c, null, .{});"));
    // And the three refusals.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Progress status=\"loud\" />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'loud' is not a status: neutral, info, success, warning or danger"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Progress class=\"w-full\" />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Progress>: say width={200} instead"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Progress>half</Progress>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <Progress> is empty: it draws the bar"));
}

test "a Carousel writes its own slide, wrapping at the ends when it loops" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { signal, Text, Carousel } from \"nanoui\";\n";
    const loops = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const slide = signal(0);\n" ++
        "  return <Carousel value={slide()} count={3} loop>\n" ++
        "    {slide() === 0 && <Text>One</Text>}\n" ++
        "  </Carousel>;\n" ++
        "}\n", "test.tsx");
    // The slide is the view's, drawn above the chrome.
    try testing.expect(has(loops, "if (s.slide == 0) {"));
    try testing.expect(has(loops, "kit.iconButton(c, \"chevron.left\""));
    try testing.expect(has(loops, "kit.iconButton(c, \"chevron.right\""));
    try testing.expect(has(loops, "for (0..@as(usize, @intCast(3))) |at"));
    try testing.expect(has(loops, "ui.pressable(c, .{ .width = .{ .px = 6 }"));
    try testing.expect(has(loops, "c.end();"));
    // A loop wraps: past the last is the first again, and back from the first.
    try testing.expect(has(loops, "if (s.slide + 1 < @as(i32, @intCast(3))) s.slide + 1 else 0"));
    try testing.expect(has(loops, "if (s.slide > 0) s.slide - 1 else @as(i32, @intCast(3)) - 1"));
    // Without it, both ends stop.
    const clamps = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const slide = signal(0);\n" ++
        "  return <Carousel value={slide()} count={3} dots={false} />;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(clamps, "@min(s.slide + 1, @as(i32, @intCast(3)) - 1)"));
    try testing.expect(has(clamps, "@max(0, s.slide - 1)"));
    // Its parts can be turned off, and with both off it draws nothing.
    try testing.expect(!has(clamps, "ui.pressable(c,"));
    const bare = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const slide = signal(0);\n" ++
        "  return <Carousel value={slide()} count={3} dots={false} arrows={false} />;\n" ++
        "}\n", "test.tsx");
    try testing.expect(!has(bare, "chevron.right"));
    try testing.expect(!has(bare, "ui.pressable(c,"));
    // And what it cannot do says so.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const slide = signal(0);\n" ++
        "  return <Carousel value={slide()} />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <Carousel> needs count={3}: how many slides there are"));
}
