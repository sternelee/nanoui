//! `<List>`: a virtualised column, its row written as an arrow.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");
const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

const head = "import { signal, Column, Row, Text, List } from \"nanoui\";\ninterface Task { id: number; title: string }\n";

test "a List walks the rows the view holds, the index bound to the arrow" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const tasks = signal<Task[]>([]);\n" ++
        "  return <Column><List count={tasks().length} rowHeight={24} height={160}\n" ++
        "     row={(i) => <Row class=\"items-center\"><Text>{tasks()[i].title}</Text></Row>} /></Column>;\n" ++
        "}\n", "test.tsx");
    // The cursor the framework lists with, and the index it hands out.
    try testing.expect(has(out, "var rows"));
    try testing.expect(has(out, "ui.list(c, .{ .count = @as(usize, @intCast("));
    try testing.expect(has(out, ".row_height = 24"));
    try testing.expect(has(out, ".height = .{ .px = 160 }"));
    try testing.expect(has(out, "while (rows"));
    try testing.expect(has(out, "next()) |at"));
    // The arrow's parameter is the index, a number to the body.
    try testing.expect(has(out, "const idx"));
    try testing.expect(has(out, "= @intCast(at"));
    try testing.expect(has(out, "s.tasks[@intCast(idx"));
    try testing.expect(has(out, ".end();"));
}

test "a List refuses a row it cannot draw, and says what it needs" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const n = signal(0);\n" ++
        "  return <Column><List count={n()} /></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <List> needs row={(i) => <Row>…</Row>}: the row it draws"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const n = signal(0);\n" ++
        "  const r = signal(0);\n" ++
        "  return <Column><List count={n()} row={r} /></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <List>'s row is an arrow"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const n = signal(0);\n" ++
        "  return <Column><List row={(i) => <Text>x</Text>} /></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <List> needs count="));
    // A list draws its own rows, so it holds none of its own.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const n = signal(0);\n" ++
        "  return <Column><List count={n()} row={(i) => <Text>x</Text>}><Text>y</Text></List></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <List> is empty: its rows are the row={…} arrow"));
}
