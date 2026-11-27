//! The pickers' own tests: what a `Select`, a `RadioGroup` and a
//! `NumberInput` write for the signal each is bound to, and what each refuses
//! — by name, at the prop's line.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");

const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

const head = "import { signal, View, Select, RadioGroup, NumberInput } from \"nanoui\";\n";

test "a Select over a string signal writes the option it chose back through the setter" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const name = signal(\"open\");\n" ++
        "  return <View><Select value={name()} options={[\"all\", \"open\"]} placeholder=\"Any\" width={140} /></View>;\n" ++
        "}", "test.tsx");
    // `kit` is named in the preamble only because a picker is used.
    try testing.expect(has(out, "const motion = ui.motion;\nconst kit = nanoui.kit;\n"));
    try testing.expect(has(out, "const opts: []const []const u8 = &.{ \"all\", \"open\" };"));
    try testing.expect(has(out, "var chosen: ?usize = null;"));
    try testing.expect(has(out, "if (std.mem.eql(u8, s.name, o)) {"));
    try testing.expect(has(out, "if (kit.select(c, \"tsx_select_0\", opts, &chosen, .{ .placeholder = \"Any\", .width = 140 })) {"));
    // Nothing chosen has nothing to write.
    try testing.expect(has(out, "if (chosen) |at| {"));
    try testing.expect(has(out, "s.setName(opts[at]);"));
}

test "a Select over a union signal reads @tagName and writes tsxTag" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "type Filter = \"all\" | \"open\";\n" ++
        "function App() {\n" ++
        "  const filter = signal<Filter>(\"all\");\n" ++
        "  return <Select value={filter()} options={[\"all\", \"open\"]} />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "if (std.mem.eql(u8, @tagName(s.filter), o)) {"));
    try testing.expect(has(out, "s.filter = tsxTag(Filter, opts[at]);"));
}

test "a Select over a number signal is the index, and a negative one shows the placeholder" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const idx = signal(1);\n" ++
        "  return <Select value={idx()} options={[\"x\", \"y\"]} />;\n" ++
        "}", "test.tsx");
    // A number is not matched against the options: it is the option's index,
    // and below zero there is no choice at all.
    try testing.expect(has(out, "var chosen: ?usize = null;"));
    try testing.expect(has(out, "if (s.idx >= 0) chosen = @min(@as(usize, @intCast(s.idx)), opts.len - 1);"));
    try testing.expect(!has(out, "for (opts, 0..) |o, at|"));
    try testing.expect(has(out, "if (chosen) |at| {"));
    try testing.expect(has(out, "s.idx = @intCast(at);"));
}

test "a RadioGroup is horizontal and disabled, and writes back the index it holds" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const kind = signal(1);\n" ++
        "  return <RadioGroup value={kind()} options={[\"Small\", \"Large\"]} horizontal disabled />;\n" ++
        "}", "test.tsx");
    // A group always shows one of its options: below zero is the first.
    try testing.expect(has(out, "var chosen: usize = if (s.kind < 0) 0 else @min(@as(usize, @intCast(s.kind)), opts.len - 1);"));
    try testing.expect(has(out, "if (kit.radioGroup(c, opts, &chosen, .{ .horizontal = true, .disabled = true })) {"));
    // A number's choice is its index: no `?usize`, and no option matched by text.
    try testing.expect(has(out, "s.kind = @intCast(chosen);"));
    try testing.expect(!has(out, "if (chosen) |at|"));
}

test "a RadioGroup over a string signal matches the options, the first when none does" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const kind = signal(\"Large\");\n" ++
        "  return <RadioGroup value={kind()} options={[\"Small\", \"Large\"]} />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "var chosen: usize = 0;"));
    try testing.expect(has(out, "if (std.mem.eql(u8, s.kind, o)) {"));
    try testing.expect(has(out, "if (kit.radioGroup(c, opts, &chosen, .{})) {"));
    try testing.expect(has(out, "s.setKind(opts[chosen]);"));
}

test "a NumberInput edits an f64 through its pointer, with its own bounds" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const estimate = signal<f64>(15);\n" ++
        "  return <NumberInput value={estimate()} min={5} max={120} step={5} decimals={0} width={110} />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "estimate: f64 = 15,"));
    try testing.expect(has(out, "_ = kit.numberInput(c, &s.estimate, .{ .min = 5, .max = 120, .step = 5, .decimals = 0, .width = 110 });"));
}

test "a picker's onChange runs after the signal is written, on the signal's new value" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const name = signal(\"a\");\n" ++
        "  const kind = signal(\"Small\");\n" ++
        "  const estimate = signal<f64>(15);\n" ++
        "  const hits = signal(0);\n" ++
        "  return <View>\n" ++
        "    <Select value={name()} options={[\"a\", \"b\"]} onChange={(v) => hits.update((n) => n + 1)} />\n" ++
        "    <RadioGroup value={kind()} options={[\"Small\", \"Large\"]} onChange={(v) => hits.update((n) => n + 1)} />\n" ++
        "    <NumberInput value={estimate()} onChange={(v) => hits.update((n) => n + 2)} />\n" ++
        "  </View>;\n" ++
        "}", "test.tsx");
    // One handler per picker, each inside the branch that wrote the signal.
    try testing.expectEqual(@as(usize, 3), std.mem.count(u8, out, "if (kit."));
    try testing.expectEqual(@as(usize, 2), std.mem.count(u8, out, "s.hits = (s.hits + 1);"));
    try testing.expect(has(out, "s.hits = (s.hits + 2);"));
    // Written back first, then the handler: the arrow sees the new value.
    const wrote = std.mem.indexOf(u8, out, "s.setName(opts[at]);").?;
    const then = std.mem.indexOf(u8, out, "s.hits = (s.hits + 1);").?;
    try testing.expect(then > wrote);
    const num = std.mem.indexOf(u8, out, "if (kit.numberInput").?;
    try testing.expect(std.mem.indexOf(u8, out, "s.hits = (s.hits + 2);").? > num);
}

test "a picker is not a box: a class says width, and it draws its options" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Select class=\"p-4\" value={n()} options={[\"a\"]} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Select>: say width={140} instead"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <RadioGroup className=\"gap-2\" value={n()} options={[\"a\"]} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'className' on a <RadioGroup>: it draws its own rows: say horizontal to put them on one line"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <NumberInput value={n()}>hours</NumberInput>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <NumberInput> is empty: it draws its options"));
    try testing.expectEqual(@as(u32, 3), x.line);
}

test "a prop a picker doesn't take is refused, naming the ones it does" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Select value={n()} options={[\"a\"]} widht={120} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Select> takes options, value, placeholder, width, disabled and onChange"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <RadioGroup value={n()} options={[\"a\"]} width={120} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<RadioGroup> takes options, value, horizontal, disabled and onChange"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <NumberInput value={n()} placeholder=\"x\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<NumberInput> takes value, min, max, step, decimals, width and onChange"));
}

test "a picker's options are an array literal of strings: each way it isn't, its own message" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(\"a\");\n  return <Select value={n()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Select> needs options={[\"a\", \"b\"]}"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(\"a\");\n  return <Select value={n()} options={some} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Select>'s options are an array of strings: options={[\"a\", \"b\"]}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(\"a\");\n  return <RadioGroup value={n()} options={[]} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <RadioGroup> needs at least one option"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(\"a\");\n  return <Select value={n()} options={[...opts]} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Select>'s options are written out: a spread names no choices"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(\"a\");\n  return <Select value={n()} options={[\"a\", 2]} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Select>'s options are strings"));
    try testing.expectEqual(@as(u32, 4), x.line);
}

test "a picker's value is the signal it edits, and what it holds is refused by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Select options={[\"a\"]} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Select> needs value={signal()}: the signal it edits"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(\"a\");\n  return <Select value={n() + \"x\"} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Select>'s value is the signal it edits: value={name()}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <RadioGroup value={kind()} options={[\"a\"]} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'kind' is not a signal: <RadioGroup>'s value is a signal it edits"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const on = signal(false);\n  return <RadioGroup value={on()} options={[\"a\"]} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <RadioGroup>'s value signal holds a string, a union or a number, not a boolean"));
}

test "a NumberInput edits an f64, and says so when the signal holds anything else" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(0);\n  return <NumberInput value={n()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'n' holds an i32: a <NumberInput> edits an f64, so say signal<f64>(0)"));
    try testing.expectEqual(@as(u32, 4), x.line);
    // An `f32` is a whole-number signal's other tent: still not an `f64`.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const v = signal(1.5);\n  return <NumberInput value={v()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'v' holds an f32: a <NumberInput> edits an f64"));
}

test "two Selects in one row keep their own ids, and kit is named only when needed" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const a = signal(\"x\");\n" ++
        "  const b = signal(\"y\");\n" ++
        "  return <View><Row><Select value={a()} options={[\"x\"]} /><Select value={b()} options={[\"y\"]} /></Row></View>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "kit.select(c, \"tsx_select_0\", opts, &chosen"));
    try testing.expect(has(out, "kit.select(c, \"tsx_select_1\", opts, &chosen"));
    // The ids differ, so the list one opens is not the other's.
    try testing.expect(!has(out, "tsx_select_2"));
    var y = case.ctx();
    const plain = try compiler.compile(&y, "import { View, Text } from \"nanoui\";\nfunction App() {\n  return <View><Text>x</Text></View>;\n}", "test.tsx");
    try testing.expect(!has(plain, "nanoui.kit"));
}
