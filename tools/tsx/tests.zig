//! The TSX compiler's own tests: tokens, the tree, the classes, and the Zig
//! it writes — including the errors it reports, since a compiler that fails
//! quietly is worse than none.
const std = @import("std");
const testing = std.testing;
const token = @import("token.zig");
const diag = @import("diag.zig");
const parse = @import("parse.zig");
const style = @import("style.zig");
const compiler = @import("main.zig");

const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

test {
    // The language's later features, the pickers, the kit's own widgets, the
    // toaster, the two elements opened by what they wrap, and the components
    // made of boxes (a tree, a table, a command): their tests live in files
    // of their own.
    // The language's later features, the pickers, the kit's own widgets, the
    // toaster, and the two elements opened by what they wrap: their tests
    // live in files of their own.
    _ = @import("tests_lang.zig");
    _ = @import("tests_pickers.zig");
    _ = @import("tests_kit.zig");
    _ = @import("tests_toast.zig");
    _ = @import("tests_layout.zig");
    _ = @import("tests_types.zig");
    _ = @import("tests_media.zig");
    _ = @import("tests_data.zig");
    _ = @import("tests_date.zig");
    _ = @import("tests_flow.zig");
    _ = @import("tests_list.zig");
    _ = @import("tests_canvas.zig");
    _ = @import("tests_overlay.zig");
    _ = @import("tests_components.zig");
    // widgets: their tests live in files of their own.
    _ = @import("tests_lang.zig");
    _ = @import("tests_pickers.zig");
    _ = @import("tests_kit.zig");
}

test "tokens: strings, templates and comments" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    var lex = token.Lexer.init(&x, "// skipped\nconst a = \"x\\\"y\"; `n ${b}`");
    try testing.expectEqualStrings("const", (try lex.next()).text);
    try testing.expectEqualStrings("a", (try lex.next()).text);
    try testing.expectEqualStrings("=", (try lex.next()).text);
    try testing.expectEqualStrings("x\"y", (try lex.next()).text);
    try testing.expectEqualStrings(";", (try lex.next()).text);
    try testing.expectEqualStrings("n ${b}", (try lex.next()).text);
    try testing.expectEqual(.eof, (try lex.next()).kind);
}

test "JSX's text keeps a space before an expression, and drops indentation" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    var lex = token.Lexer.init(&x, "\n   count {x} / done\n   ");
    lex.setMode(.jsx_text);
    try testing.expectEqualStrings("count ", (try lex.next()).text);
    try testing.expectEqualStrings("{", (try lex.next()).text);
    try testing.expectEqualStrings("x", (try lex.next()).text);
    try testing.expectEqualStrings("}", (try lex.next()).text);
    lex.setMode(.jsx_text);
    try testing.expectEqualStrings(" / done", (try lex.next()).text);
}

test "a program is its components" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    var p = try parse.Parser.init(&x, "import { View } from \"nanoui\";\nfunction App() { return <View />; }\nconst Other = () => <View />;");
    const prog = try parse.program(&p);
    try testing.expectEqual(@as(usize, 2), prog.components.len);
    try testing.expectEqualStrings("App", prog.components[0].name);
    try testing.expectEqualStrings("Other", prog.components[1].name);
}

test "classes become Div calls and text styles" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const s = try style.parse(&x, "row items-center gap-2 p-4 bg-blue-600 rounded-lg text-sm text-gray-500 font-semibold", .box, 1);
    const calls = try join(case.arena.allocator(), s.calls.items);
    for ([_][]const u8{ ".row()", ".itemsCenter()", ".gap(8)", ".p(16)", ".bg(ui.Color.hex(0x2563eb))", ".rounded(12)" }) |call| {
        try testing.expect(has(calls, call));
    }
    try testing.expectEqual(@as(f32, 14), s.text.size.?);
    try testing.expectEqual(@as(u32, 0x6b7280), s.text.color.?);
    try testing.expectEqualStrings(".semibold", s.text.weight.?);
}

fn join(a: std.mem.Allocator, calls: []const []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (calls) |c| try out.appendSlice(a, c);
    return out.items;
}

test "a signal is a field, and its update is an assignment" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x,
        \\import { signal, View, Text, Button } from "nanoui";
        \\function App() {
        \\  const count = signal(0);
        \\  return (
        \\    <View class="gap-2">
        \\      <Text>Count: {count()}</Text>
        \\      <Button onPress={() => count.update((n) => n + 1)}>Add</Button>
        \\    </View>
        \\  );
        \\}
    , "test.tsx");
    try testing.expect(has(out, "    count: i32 = 0,\n"));
    try testing.expect(has(out, "pub const State = struct {\n    gpa: std.mem.Allocator,\n"));
    try testing.expect(has(out, "const d1 = ui.div(c).gap(8);"));
    try testing.expect(has(out, "tsxFmt(c, \"Count: {}\", .{ s.count })"));
    try testing.expect(has(out, "s.count = (s.count + 1);"));
}

test "an unknown class is an error that names it" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, "function App() { return <View class=\"margin-x-4\" />; }", "test.tsx"));
    try testing.expect(has(x.msg, "margin-x-4"));
}

test "a margin says what to use instead" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, "function App() { return <View class=\"mt-4\" />; }", "test.tsx"));
    try testing.expect(has(x.msg, "no margins"));
}

test "a class on Text that a text cannot draw is an error" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, "function App() { return <Text class=\"bg-white\">x</Text>; }", "test.tsx"));
    try testing.expect(has(x.msg, "a text has no box"));
}

test "an unknown name is an error at its line" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x,
        \\function App() {
        \\  return <View class="gap-1"><Text>{missing()}</Text></View>;
        \\}
    , "test.tsx"));
    try testing.expect(has(x.msg, "no function 'missing'"));
}

test "if, list and ternary render as Zig's own" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x,
        \\import { signal, View, Text } from "nanoui";
        \\function App() {
        \\  const open = signal(false);
        \\  const tasks = signal(0);
        \\  return (
        \\    <View>
        \\      {open() ? <Text>Shown</Text> : <Text>Hidden</Text>}
        \\      {open() && <Text>Only when open</Text>}
        \\      <Text>{tasks() === 0 ? "none" : "some"}</Text>
        \\    </View>
        \\  );
        \\}
    , "test.tsx");
    try testing.expect(has(out, "if (s.open) {"));
    try testing.expect(has(out, "} else {"));
    try testing.expect(has(out, "if (s.open) {\n            ui.text(c, tsxStr(c, \"Only when open\")"));
}

test "a component is a call, and props are refused by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x,
        \\function Header() { return <Text>Head</Text>; }
        \\function App() { return <Header />; }
    , "test.tsx");
    try testing.expect(has(out, "Header(s, c);"));
    try testing.expectError(error.Syntax, compiler.compile(&x, "function App(props: any) { return <Text>x</Text>; }", "test.tsx"));
    try testing.expect(has(x.msg, "props"));
}

const typed_src =
    \\import { signal, View, Text, Button } from "nanoui";
    \\interface Task {
    \\  id: number;
    \\  title: string;
    \\  done: boolean;
    \\}
    \\function App() {
    \\  const tasks = signal<Task[]>([]);
    \\  const name = signal("Ada");
    \\  return (
    \\    <View>
    \\      <Text>{name()}</Text>
    \\      {tasks().map((t, i) => (
    \\        <Row key={t.id}><Text>{t.title}</Text></Row>
    \\      ))}
    \\      <Button onPress={() => tasks.set([...tasks(), { id: tasks().length, title: `Task ${tasks().length}`, done: false }])}>Add</Button>
    \\      <Button onPress={() => tasks.update((list) => list.map((x) => x.id === 1 ? { ...x, done: !x.done } : x))}>Toggle</Button>
    \\      <Button onPress={() => tasks.update((list) => list.filter((x) => x.title !== "gone"))}>Remove</Button>
    \\    </View>
    \\  );
    \\}
;

test "an interface is a struct, a typed list signal owns memory" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, typed_src, "test.tsx");
    try testing.expect(has(out, "pub const Task = struct {\n    id: i32,\n    title: []const u8,\n    done: bool,\n};"));
    try testing.expect(has(out, "tasks: []const Task = &.{},"));
    try testing.expect(has(out, "name: []const u8 = \"\","));
    try testing.expect(has(out, "pub fn init(gpa: std.mem.Allocator) State {"));
    try testing.expect(has(out, "s.setName(\"Ada\");"));
    try testing.expect(has(out, "pub fn setTasks(s: *State, v: []const Task) void {"));
    try testing.expect(has(out, "const copy = dupeTaskList(s.gpa, v) catch return;"));
    try testing.expect(has(out, "s.retire(.{ .task_list = s.tasks });"));
    try testing.expect(has(out, "fn dupeTask(a: std.mem.Allocator, v: Task) std.mem.Allocator.Error!Task {"));
    try testing.expect(has(out, ".title = try dupeStr(a, v.title),"));
    try testing.expect(has(out, "for (v) |*item| freeTask(a, item);"));
    try testing.expect(has(out, "s.sweep();\n    App(s, c);"));
}

test "lists: map keys by the row, set spreads, update maps or filters" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, typed_src, "test.tsx");
    try testing.expect(has(out, "for (s.tasks, 0..) |t, i| {"));
    try testing.expect(has(out, "ui.keyInt(c, @intCast(t.id));"));
    try testing.expect(has(out, ".appendSlice(c.alloc(), s.tasks) catch {};"));
    try testing.expect(has(out, "Task{ .id = @as(i32, @intCast(s.tasks.len)), .title = tsxFmt(c, \"Task {}\", .{ @as(i32, @intCast(s.tasks.len)) }), .done = false }"));
    try testing.expect(has(out, "var v = x;"));
    try testing.expect(has(out, "v.done = !(x.done);"));
    // The nested block has its own label (`blk3` here), and breaks to it.
    try testing.expect(has(out, "break :blk3 v;"));
    try testing.expect(has(out, "if (!std.mem.eql(u8, x.title, \"gone\")) blk"));
    try testing.expect(has(out, "_l.append(c.alloc(), x) catch {};"));
    try testing.expect(has(out, "s.setTasks(&.{});") == false);
}

test "a list signal names its type, an array literal takes one from context" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, "function App() { const xs = signal([]); return <Text>x</Text>; }", "test.tsx"));
    try testing.expect(has(x.msg, "names its type"));
    try testing.expectError(error.Syntax, compiler.compile(&x, "function App() { return <Text>{[1, 2]}</Text>; }", "test.tsx"));
    try testing.expect(has(x.msg, "needs a type"));
    try testing.expectError(error.Syntax, compiler.compile(&x, "function App() { const xs = signal<Fake[]>([]); return <Text>x</Text>; }", "test.tsx"));
    try testing.expect(has(x.msg, "no interface or union named 'Fake'"));
}

test "a record literal gives every field, and has a known field" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, "import { signal } from \"nanoui\";\ninterface Task { id: number; title: string }\nfunction App() { const t: Task = { id: 1 }; return <Text>x</Text>; }", "test.tsx"));
    try testing.expect(has(x.msg, "'Task' has no 'title'"));
    try testing.expectError(error.Syntax, compiler.compile(&x, "import { signal } from \"nanoui\";\ninterface Task { id: number }\nfunction App() { const t: Task = { id: 1, nope: 2 }; return <Text>x</Text>; }", "test.tsx"));
    try testing.expect(has(x.msg, "'Task' has no field 'nope'"));
}

test "interfaces: aliases and other types are refused by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, "type Id = number;\nfunction App() { return <Text>x</Text>; }", "test.tsx"));
    try testing.expect(has(x.msg, "object type"));
    try testing.expectError(error.Syntax, compiler.compile(&x, "type Task = { id: any };\nfunction App() { return <Text>x</Text>; }", "test.tsx"));
    try testing.expect(has(x.msg, "'any' is not in the subset"));
}

const controls_src =
    \\import { signal, View, Text, TextField, Checkbox, Toggle, Slider } from "nanoui";
    \\function App() {
    \\  const name = signal("Ada");
    \\  const on = signal(false);
    \\  const volume = signal(0.0);
    \\  return (
    \\    <View>
    \\      <TextField value={name()} placeholder="Name" password width={120} onSubmit={() => name.set("")} onChange={(v) => name.set(v)} />
    \\      <Checkbox checked={on()}>Agree</Checkbox>
    \\      <Toggle checked={on()} title="Wi-Fi" onChange={(v) => on.set(v)} />
    \\      <Slider value={volume()} min={0} max={2} label="Volume" />
    \\      <Text>{name()} {name().length}</Text>
    \\    </View>
    \\  );
    \\}
;

test "a TextField edits its signal's buffer; checkbox, toggle and slider take the field's pointer" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, controls_src, "test.tsx");
    try testing.expect(has(out, "name: ui.TextBuffer = .{},"));
    try testing.expect(has(out, "on: bool = false,"));
    try testing.expect(has(out, "volume: f32 = 0,"));
    try testing.expect(has(out, "s.name.set(\"Ada\");"));
    try testing.expect(has(out, "s.name.deinit();"));
    try testing.expect(has(out, "const it2 = ui.textField(c, &s.name, .{ .placeholder = \"Name\", .width = .{ .px = 120 }, .password = true });"));
    try testing.expect(has(out, "if (it2.changed) {"));
    try testing.expect(has(out, "s.name.set(s.name.text());"));
    try testing.expect(has(out, "if (it2.submitted) {"));
    try testing.expect(has(out, "s.name.set(\"\");"));
    try testing.expect(has(out, "_ = ui.checkbox(c, \"Agree\", &s.on);"));
    try testing.expect(has(out, "const it4 = ui.toggle(c, \"Wi-Fi\", &s.on);"));
    try testing.expect(has(out, "if (it4) {"));
    try testing.expect(has(out, "s.on = s.on;"));
    try testing.expect(has(out, "_ = ui.slider(c, &s.volume, .{ .min = 0, .max = 2, .label = \"Volume\" });"));
    try testing.expect(has(out, "tsxFmt(c, \"{} {}\", .{ s.name.text(), @as(i32, @intCast(s.name.text().len)) })"));
}

test "a widget's binding is a signal of the type it edits" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, "import { signal, TextField } from \"nanoui\";\nfunction App() { const d = signal(\"\"); return <TextField value={d() + \"x\"} />; }", "test.tsx"));
    try testing.expect(has(x.msg, "is the signal it edits"));
    try testing.expectError(error.Syntax, compiler.compile(&x, "import { signal, TextField } from \"nanoui\";\nfunction App() { const n = signal(0); return <TextField value={n()} />; }", "test.tsx"));
    try testing.expect(has(x.msg, "'n' holds a number"));
    try testing.expectError(error.Syntax, compiler.compile(&x, "import { signal, Slider } from \"nanoui\";\nfunction App() { const n = signal(0); return <Slider value={n()} />; }", "test.tsx"));
    try testing.expect(has(x.msg, "a slider's signal holds a float"));
    try testing.expectError(error.Syntax, compiler.compile(&x, "import { Checkbox } from \"nanoui\";\nfunction App() { return <Checkbox checked={on()} />; }", "test.tsx"));
    try testing.expect(has(x.msg, "'on' is not a signal"));
    try testing.expectError(error.Syntax, compiler.compile(&x, "import { Checkbox } from \"nanoui\";\nfunction App() { return <Checkbox checked={true} />; }", "test.tsx"));
    try testing.expect(has(x.msg, "is the signal it edits"));
}

const props_src =
    \\import { signal, View, Text, Button } from "nanoui";
    \\interface Task { id: number; title: string; done: boolean; }
    \\function Row({ task, onToggle, onRemove }: { task: Task; onToggle: () => void; onRemove: () => void }) {
    \\  return <Button onPress={onToggle}>{task.title}</Button>;
    \\}
    \\function App() {
    \\  const tasks = signal<Task[]>([]);
    \\  function add() { tasks.set([...tasks(), { id: 1, title: "x", done: false }]); }
    \\  return (
    \\    <View>
    \\      <Button onPress={add}>Add</Button>
    \\      {tasks().map((t) => <Row task={t} onToggle={() => tasks.update((l) => l.filter((x) => x.id !== t.id))} />)}
    \\    </View>
    \\  );
    \\}
;

test "props: a struct per component, a Callback per callback, captures as a context" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, props_src, "test.tsx");
    try testing.expect(has(out, "pub const Row_Props = struct {\n    task: Task,\n    onToggle: Callback = .{},\n    onRemove: Callback = .{},\n};"));
    try testing.expect(has(out, "fn Row(s: *State, c: *ui.Context, p: Row_Props) void {"));
    try testing.expect(has(out, "const Callback = struct {\n    ctx: ?*const anyopaque = null,"));
    try testing.expect(has(out, "pub fn call(self: Callback, s: *State, c: *ui.Context) void {"));
    try testing.expect(has(out, "p.onToggle.call(s, c);"));
    // The call site builds the context in the frame's memory, and the
    // function reads it as `cap.f0`. (The numbers in the names are the
    // compiler's own.)
    try testing.expect(has(out, "_Ctx = struct {\n    f0: Task,\n};"));
    try testing.expect(has(out, "= c.alloc().create(cb"));
    try testing.expect(has(out, "_Ctx) catch return;"));
    try testing.expect(has(out, ".* = .{ .f0 = t };"));
    try testing.expect(has(out, ".onToggle = .{ .ctx = "));
    try testing.expect(has(out, "_Ctx = @ptrCast(@alignCast(ctx.?));"));
    try testing.expect(has(out, "if (x.id != cap.f0.id) blk"));
    try testing.expect(has(out, "_l.append(c.alloc(), x) catch {};"));
    // A function the view declared is written like a callback, and called by name.
    try testing.expect(has(out, "fn add2(ctx: ?*const anyopaque, s: *State, c: *ui.Context) void {"));
    try testing.expect(has(out, "add2(null, s, c);"));
}

test "props: missing, unknown and mistyped are refused by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { View, Text } from \"nanoui\";\ninterface Task { id: number }\n";
    const row = "function Row({ task }: { task: Task }) { return <Text>{task.id}</Text>; }\n";
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ row ++ "function App() { return <Row />; }", "test.tsx"));
    try testing.expect(has(x.msg, "'Row' needs prop 'task'"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ row ++ "function App() { return <Row task={{ id: 1 }} extra={1} />; }", "test.tsx"));
    try testing.expect(has(x.msg, "'Row' has no prop 'extra'"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ row ++ "function App() { return <Row task=\"x\" />; }", "test.tsx"));
    try testing.expect(has(x.msg, "is a string, not a Task"));
    try testing.expectError(error.Syntax, compiler.compile(&x, "import { View, Text } from \"nanoui\";\nfunction App({ n }: { n: number }) { return <Text>x</Text>; }", "test.tsx"));
    try testing.expect(has(x.msg, "'App' is the root: it takes no props"));
    try testing.expectError(error.Syntax, compiler.compile(&x, "import { View, Text } from \"nanoui\";\nfunction Row({ onGo }: { onGo: () => number }) { return <Text>x</Text>; }\nfunction App() { return <Row />; }", "test.tsx"));
    try testing.expect(has(x.msg, "returns nothing"));
}

const pictures_src =
    \\import { View, Image, Svg } from "nanoui";
    \\function App() {
    \\  return (
    \\    <View>
    \\      <Image src="./logo.png" width={120} height={120} radius={12} opacity={0.9} />
    \\      <Image key={1} src="./logo.png" maxWidth={320} maxHeight={200} scale={1} />
    \\      <Svg src="./mark.svg" size={16} color="blue-600" />
    \\    </View>
    \\  );
    \\}
;

test "a picture is an @embedFile const, written once per src" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, pictures_src, "test.tsx");
    try testing.expect(has(out, "/// `./logo.png`, embedded at build time.\nconst tsx_asset_0 = @embedFile(\"./logo.png\");"));
    try testing.expect(has(out, "/// `./mark.svg`, embedded at build time.\nconst tsx_asset_1 = @embedFile(\"./mark.svg\");"));
    // The consts go after the imports and before the types they are used in.
    const at = std.mem.indexOf(u8, out, "const tsx_asset_0").?;
    try testing.expect(at > std.mem.indexOf(u8, out, "const motion = ui.motion;").?);
    try testing.expect(at < std.mem.indexOf(u8, out, "pub const State = struct {").?);
    // The same src twice is one const, read by both elements.
    try testing.expectEqual(@as(usize, 2), std.mem.count(u8, out, ".bytes = tsx_asset_0"));
    try testing.expect(!has(out, "tsx_asset_2"));
    // `key` names the element in a list, as on every other element.
    try testing.expect(has(out, "ui.keyInt(c, @intCast(1));"));
}

test "a picture's path is written from the generated file, not the .tsx" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    // The generated file sits in `out/`, so the .tsx's own directory is
    // `out/`: the `./` in a src is that prefix, written once.
    const out = try compiler.compileWhere(&x, pictures_src, "test.tsx", .{ .prefix = "out/" });
    try testing.expect(has(out, "const tsx_asset_0 = @embedFile(\"out/logo.png\");"));
    try testing.expect(has(out, "const tsx_asset_1 = @embedFile(\"out/mark.svg\");"));
    // A src without one joins the prefix as it is.
    var y = case.ctx();
    const plain = try compiler.compileWhere(&y, "import { Image } from \"nanoui\";\nfunction App() {\n  return <Image src=\"assets/a.png\" />;\n}", "test.tsx", .{ .prefix = "out/" });
    try testing.expect(has(plain, "const tsx_asset_0 = @embedFile(\"out/assets/a.png\");"));
    // The key stays the path the author wrote: it is the cache's name.
    try testing.expect(has(plain, ".key = \"assets/a.png\""));
}

test "an Image's size is a box of its own, or the most room it takes" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, pictures_src, "test.tsx");
    try testing.expect(has(out, "_ = ui.image(c, .{ .key = \"./logo.png\", .bytes = tsx_asset_0, .box = .{ .w = 120, .h = 120 }, .radius = 12, .opacity = 0.9 });"));
    try testing.expect(has(out, "_ = ui.image(c, .{ .key = \"./logo.png\", .bytes = tsx_asset_0, .max_width = 320, .max_height = 200, .scale = 1 });"));
}

test "an Svg is a document at a size, its shape in a colour" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, pictures_src, "test.tsx");
    try testing.expect(has(out, "_ = ui.svg(c, .{ .key = \"./mark.svg\", .bytes = tsx_asset_1, .size = 16, .color = ui.Color.hex(0x2563eb) });"));
}

test "a picture's src is required, a literal, and relative to the .tsx" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { signal, Image } from \"nanoui\";\n";
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Image />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Image> needs src=\"./picture.png\": the file it shows"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const name = signal(\"\");\n  return <Image src={name()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'src' is a string literal: a picture is embedded when the app is built"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Image src=\"/etc/passwd\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a src is relative to the .tsx file"));
}

test "a src that isn't there fails at its line, naming the file" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const src = "import { Image } from \"nanoui\";\nfunction App() {\n  return <Image src=\"./no-such-picture.png\" />;\n}";
    try testing.expectError(error.Syntax, compiler.compileWhere(&x, src, "test.tsx", .{ .dir = ".", .io = testing.io }));
    try testing.expect(has(x.msg, "'./no-such-picture.png' can't be read: FileNotFound (relative to .)"));
    try testing.expectEqual(@as(u32, 3), x.line);
}

test "a picture has no box: a class on an Image says what to use" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { Image } from \"nanoui\";\n";
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Image src=\"./a.png\" class=\"p-4\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on an <Image>: a picture has no box here, so say radius={12} or opacity={0.8}"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Image src=\"./a.png\" className=\"p-4\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'className' on an <Image>"));
}

test "an Image's width and height go together, or it keeps its own size" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { Image } from \"nanoui\";\n";
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Image src=\"./a.png\" width={120} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "an <Image>'s width and height go together, or it keeps its own size"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Image src=\"./a.png\" height={120} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "go together"));
}

test "a prop a picture doesn't take is refused, and so is a colour's name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { Image, Svg } from \"nanoui\";\n";
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Image src=\"./a.png\" widht={120} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Image> takes src, width, height, maxWidth, maxHeight, radius, opacity and scale"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Svg src=\"./m.svg\" widht={12} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Svg> takes src, size, width, height and color"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Svg src=\"./m.svg\" color=\"blurple-500\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'blurple-500' is not a colour"));
}

test "a picture is empty: it draws its file" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { Image, Svg } from \"nanoui\";\n";
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Image src=\"./a.png\">hello</Image>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "an <Image> is empty: it draws its picture"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Svg src=\"./m.svg\">hello</Svg>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "an <Svg> is empty: it draws its picture"));
}

test "a list of strings frees each by value, a list of records by pointer" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    // The free function of a string takes the slice, so the loop must not take
    // its address: the smoke screen found this on a `string[]` signal.
    const out = try compiler.compile(&x, "import { signal, Text, Each } from \"nanoui\";\n" ++
        "function App() {\n" ++
        "  const names = signal<string[]>([\"Ada\"]);\n" ++
        "  return <Each of={names()} as=\"name\"><Text>{name}</Text></Each>;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(out, "fn freeStrList(a: std.mem.Allocator, v: []const []const u8) void {"));
    try testing.expect(has(out, "for (v) |item| freeStr(a, item);"));
    try testing.expect(!has(out, "freeStr(a, *item)"));
}
