//! `<If>` and `<Each>`: the choice and the loop, named.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");
const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

const head = "import { signal, Column, Text, If, Each } from \"nanoui\";\ninterface Task { id: number; title: string }\n";

test "an If draws its children while the condition holds" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const busy = signal(false);\n" ++
        "  return <Column><If when={busy()}><Text>Working</Text></If></Column>;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(out, "if ((s.busy)) {"));
    try testing.expect(has(out, "ui.text(c, tsxStr(c, \"Working\"), .{});"));
}

test "an Each walks its list, the item bound to the name it is given" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const tasks = signal<Task[]>([]);\n" ++
        "  return <Column><Each of={tasks()} as=\"t\"><Text>{t.title}</Text></Each></Column>;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(out, "for (s.tasks) |t| {"));
    try testing.expect(has(out, "tsxStr(c, t.title)"));
    // The name is optional: `item` is what it is called without one.
    const unnamed = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const tasks = signal<Task[]>([]);\n" ++
        "  return <Column><Each of={tasks()}><Text>x</Text></Each></Column>;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(unnamed, "for (s.tasks) |item| {"));
}

test "the two refuse what they cannot walk, by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const n = signal(0);\n" ++
        "  return <Column><If when={n()}><Text>x</Text></If></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "an <If>'s when holds a number, not a bool"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const n = signal(0);\n" ++
        "  return <Column><Each of={n()}><Text>x</Text></Each></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "an <Each>'s of holds a number, not a list"));
    // And a prop neither takes is refused, naming what it does take.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <If class=\"p-2\" when={true}><Text>x</Text></If>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <If>: it is not a box"));
}

test "an Each whose rows do not read the item is still a loop" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    // Zig calls an unread capture an error, and a row that draws the same
    // thing every time is a row all the same: the binding is read once.
    const out = try compiler.compile(&x, "import { signal, Text, Each } from \"nanoui\";\n" ++
        "function App() {\n" ++
        "  const names = signal<string[]>([\"a\"]);\n" ++
        "  return <Each of={names()} as=\"name\"><Text>the same</Text></Each>;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(out, "|name| {"));
    try testing.expect(has(out, "_ = name;"));
}
