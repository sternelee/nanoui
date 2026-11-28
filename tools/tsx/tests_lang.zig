//! Tests of the language the compiler grew after it first ran: strings'
//! methods, scroll and theme classes, optional fields and local state,
//! statements, children, imports, unions, and callbacks across components.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");
const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

test "strings: methods map to the standard library" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const src =
        "import { signal, View, Text } from \"nanoui\";\n" ++
        "function App() {\n" ++
        "  const name = signal(\" ada \");\n" ++
        "  return <View>\n" ++
        "    <Text>{name().trim()}</Text>\n" ++
        "    <Text>{name().toUpperCase()}</Text>\n" ++
        "    <Text>{name().startsWith(\"a\")}</Text>\n" ++
        "    <Text>{name().includes(\"d\")}</Text>\n" ++
        "    <Text>{name().slice(0, 2)}</Text>\n" ++
        "  </View>;\n" ++
        "}\n";
    const out = try compiler.compile(&x, src, "test.tsx");
    try testing.expect(has(out, "std.mem.trim(u8, s.name, \" \\t\\r\\n\")"));
    try testing.expect(has(out, "tsxUpper(c, s.name)"));
    try testing.expect(has(out, "std.mem.startsWith(u8, s.name, \"a\")"));
    try testing.expect(has(out, "std.mem.indexOf(u8, s.name, \"d\") != null"));
    try testing.expect(has(out, "tsxSlice(s.name, 0, 2)"));
    try testing.expectError(error.Syntax, compiler.compile(&x, "import { signal, View, Text } from \"nanoui\";\nfunction App() { const n = signal(1); return <Text>{n().trim()}</Text>; }", "test.tsx"));
    try testing.expect(has(x.msg, "is not a string method"));
}

test "classes: scrolling, theme colours and motion" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, "import { View, Text } from \"nanoui\";\nfunction App() { return <View class=\"h-full overflow-y-auto bg-surface border border-border\"><Text class=\"text-muted-foreground\">x</Text></View>; }", "test.tsx");
    try testing.expect(has(out, ".scrollY()"));
    try testing.expect(has(out, ".bg(c.theme.surface)"));
    try testing.expect(has(out, ".border(c.theme.border)"));
    try testing.expect(has(out, ".color = c.theme.muted"));
    const m = try compiler.compile(&x, "import { View, Text } from \"nanoui\";\nfunction App() { return <View motion={motion.fadeIn(c)}><Text>x</Text></View>; }", "test.tsx");
    try testing.expect(has(m, ".motion(motion.fadeIn(c))"));
}

test "state: optional fields, wider numbers and local state" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const src =
        "import { signal, View, Text } from \"nanoui\";\n" ++
        "interface User { id: i64; mail?: string; }\n" ++
        "function App() {\n" ++
        "  const u: User = { id: 1 };\n" ++
        "  const open = useState(false);\n" ++
        "  return <View><Text>{u.mail ?? \"-\"}</Text></View>;\n" ++
        "}\n";
    const out = try compiler.compile(&x, src, "test.tsx");
    try testing.expect(has(out, "id: i64,"));
    try testing.expect(has(out, "mail: ?[]const u8 = null,"));
    try testing.expect(has(out, "const open = c.state(bool, \"open\");"));
    try testing.expect(has(out, "(u.mail orelse \"-\")"));
    const wide = try compiler.compile(&x, "import { signal, View, Text } from \"nanoui\";\nfunction App() { const n = signal<f64>(1.5); return <Text>{n()}</Text>; }", "test.tsx");
    try testing.expect(has(wide, "n: f64 = 1.5,"));
}

test "statements: a for loop's index and a switch" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const f =
        "import { View, Text } from \"nanoui\";\n" ++
        "function App() {\n" ++
        "  const items: number[] = [1, 2];\n" ++
        "  return <View>{items.map((v, i) => <Text>{i}</Text>)}</View>;\n" ++
        "}\n";
    const out = try compiler.compile(&x, f, "test.tsx");
    try testing.expect(has(out, "for (items, 0..) |v, i| {"));
    const s =
        "import { View, Text } from \"nanoui\";\n" ++
        "function App() {\n" ++
        "  const n = 1;\n" ++
        "  switch (n) { case 1: return <Text>one</Text>; default: return <Text>other</Text>; }\n" ++
        "}\n";
    const sw = try compiler.compile(&x, s, "test.tsx");
    try testing.expect(has(sw, "switch (n) {"));
    try testing.expect(has(sw, "1 => {"));
    try testing.expect(has(sw, "else => {"));
}

test "children: a component renders what its call site gives it" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const src =
        "import { View, Text } from \"nanoui\";\n" ++
        "function Card({ children }: { children: ReactNode }) {\n" ++
        "  return <View>{children}</View>;\n" ++
        "}\n" ++
        "function App() { return <Card><Text>hi</Text></Card>; }\n";
    const out = try compiler.compile(&x, src, "test.tsx");
    try testing.expect(has(out, "children: Callback = .{},"));
    try testing.expect(has(out, "p.children.call(s, c);"));
    try testing.expect(has(out, ".children = .{ .f = children"));
}

test "imports: a Zig module's functions are called as they are" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, "import { Text } from \"nanoui\";\nimport { greet } from \"greet.zig\";\nfunction App() { return <Text>{greet(\"a\")}</Text>; }", "test.tsx");
    try testing.expect(has(out, "const greet = @import(\"greet.zig\").greet;"));
    try testing.expect(has(out, "greet(\"a\")"));
    const ns = try compiler.compile(&x, "import { Text } from \"nanoui\";\nimport * as g from \"greet.zig\";\nfunction App() { return <Text>{g.greet(\"a\")}</Text>; }", "test.tsx");
    try testing.expect(has(ns, "const g = @import(\"greet.zig\");"));
    try testing.expect(has(ns, "g.greet(\"a\")"));
}

test "a while loop counts, and a local is written in place" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const src =
        "import { View, Text } from \"nanoui\";\n" ++
        "function App() {\n" ++
        "  let n = 0;\n" ++
        "  let i = 0;\n" ++
        "  while (i < 3) {\n" ++
        "    if (i != 1) n = n + 1;\n" ++
        "    i = i + 1;\n" ++
        "  }\n" ++
        "  return <View><Text>{n}</Text></View>;\n" ++
        "}\n";
    const out = try compiler.compile(&x, src, "test.tsx");
    // A local that is written needs a type, and `i < 3` compares: a `<`
    // after a name is type arguments only when a `(` follows the `>`.
    try testing.expect(has(out, "var i: i32 = 0;"));
    try testing.expect(has(out, "while ((i < 3)) {"));
    try testing.expect(has(out, "n = (n + 1);"));
    try testing.expect(has(out, "i = (i + 1);"));
}

test "unions: a set of strings is an enum" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const src =
        "import { signal, View, Text, Segmented } from \"nanoui\";\n" ++
        "type Status = \"open\" | \"done\";\n" ++
        "interface Task { id: number; status: Status; }\n" ++
        "function App() {\n" ++
        "  const st = signal<Status>(\"open\");\n" ++
        "  const t: Task = { id: 1, status: \"done\" };\n" ++
        "  switch (t.status) { case \"open\": return <Text>a</Text>; case \"done\": return <Text>b</Text>; }\n" ++
        "  return <View>\n" ++
        "    <Segmented value={st()} options={[\"open\", \"done\"]} />\n" ++
        "    <Text>{t.status === \"done\" ? \"yes\" : \"no\"}</Text>\n" ++
        "  </View>;\n" ++
        "}\n";
    const out = try compiler.compile(&x, src, "test.tsx");
    try testing.expect(has(out, "pub const Status = enum {\n    open,\n    done,\n};"));
    try testing.expect(has(out, "status: Status,"));
    try testing.expect(has(out, "st: Status = .open,"));
    try testing.expect(has(out, ".status = .done"));
    try testing.expect(has(out, ".open => {"));
    try testing.expect(has(out, "(t.status == .done)"));
    try testing.expect(has(out, "tsxTag(Status, opts[chosen])"));
    try testing.expect(has(out, "@tagName(s.st)"));
    // A value outside the union is refused by name.
    try testing.expectError(error.Syntax, compiler.compile(&x, "import { View, Text } from \"nanoui\";\ntype Status = \"open\" | \"done\";\nfunction App() { const s: Status = \"closed\"; return <Text>x</Text>; }", "test.tsx"));
    try testing.expect(has(x.msg, "is not a Status"));
    // A union's values are names a Zig enum holds.
    try testing.expectError(error.Syntax, compiler.compile(&x, "import { View, Text } from \"nanoui\";\ntype Status = \"in progress\";\nfunction App() { return <Text>x</Text>; }", "test.tsx"));
    try testing.expect(has(x.msg, "is not a name a Zig enum can hold"));
}

test "callbacks cross components: handed on as they are, or called inside one" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head =
        "import { signal, View, Text, Button } from \"nanoui\";\n" ++
        "interface Task { id: number; title: string; }\n" ++
        "function Row({ task, onPick, onClose }: { task: Task; onPick: (t: Task) => void; onClose: () => void }) {\n" ++
        "  return <Button onPress={() => onPick(task)}>{task.title}</Button>;\n" ++
        "}\n";
    const list =
        "function List({ task, onPick, onClose }: { task: Task; onPick: (t: Task) => void; onClose: () => void }) {\n" ++
        "  return <Row task={task} onPick={onPick} onClose={onClose} />;\n" ++
        "}\n";
    const app =
        "function App() {\n" ++
        "  const picked = signal(\"\");\n" ++
        "  const n = signal(0);\n" ++
        "  const t: Task = { id: 1, title: \"a\" };\n" ++
        "  return <List task={t} onPick={(c) => picked.set(c.title)} onClose={() => n.update((k) => k + 1)} />;\n" ++
        "}\n";
    // A component hands the callbacks it was given straight on.
    const out = try compiler.compile(&x, head ++ list ++ app, "test.tsx");
    try testing.expect(has(out, ".onPick = p.onPick"));
    try testing.expect(has(out, ".onClose = p.onClose"));
    try testing.expect(has(out, "p.onPick.call(s, c, p.task)")); // Row calls what it was given
}

test "a callback reads its component's props through its context" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const src =
        "import { signal, View, Text, Button } from \"nanoui\";\n" ++
        "interface Task { id: number; title: string; }\n" ++
        "function Row({ task, onPick, onAll }: { task: Task; onPick: (t: Task) => void; onAll: (t: Task) => void }) {\n" ++
        "  return <Button onPress={() => onPick(task)}>{task.title}</Button>;\n" ++
        "}\n" ++
        "function List({ task, onPick }: { task: Task; onPick: (t: Task) => void }) {\n" ++
        "  return <Row task={task} onPick={(chosen) => onPick(chosen)} onAll={() => onPick(task)} />;\n" ++
        "}\n" ++
        "function App() {\n" ++
        "  const picked = signal(\"\");\n" ++
        "  const t: Task = { id: 1, title: \"a\" };\n" ++
        "  return <View><List task={t} onPick={(c) => picked.set(c.title)} /><Text>{picked()}</Text></View>;\n" ++
        "}\n";
    const out = try compiler.compile(&x, src, "test.tsx");
    // The list's lambda reads both its component's callback and its task.
    // One lambda calls its component's callback with the value it was given,
    // the other with its component's task.
    try testing.expect(has(out, "return cap.f0.call(s, c, arg);"));
    try testing.expect(has(out, "    f1: Task,\n};"));
    try testing.expect(has(out, ".f0 = p.onPick, .f1 = p.task"));
    try testing.expect(has(out, "cap.f0.call(s, c, cap.f1);"));
    // A callback prop of another type is refused by name.
    try testing.expectError(error.Syntax, compiler.compile(&x, "import { View, Text } from \"nanoui\";\ninterface Task { id: number }\n" ++
        "function A({ onPick }: { onPick: (t: Task) => void }) { return <Text>x</Text>; }\n" ++
        "function B({ onGo }: { onGo: () => void }) { return <A onPick={onGo} />; }\n" ++
        "function App() { return <B onGo={() => {}} />; }\n", "test.tsx"));
    try testing.expect(has(x.msg, "is a callback, not a callback"));
}

test "a file another file calls is components generic over the state" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const src =
        \\import { Row, Text, Button } from "nanoui";
        \\interface Task { id: number; title: string; done: boolean }
        \\function TaskRow({ task, onToggle, onRemove }: { task: Task; onToggle: () => void; onRemove: (t: Task) => void }) {
        \\  return (
        \\    <Row class="items-center gap-2">
        \\      <Button variant="ghost" onPress={onToggle}>{task.done ? "Undo" : "Done"}</Button>
        \\      <Text class="text-sm">{task.title}</Text>
        \\      <Button variant="ghost" onPress={() => onRemove(task)}>Remove</Button>
        \\    </Row>
        \\  );
        \\}
    ;

    // A part: the component and its props take the caller's state type, so a
    // view in another file can hand it its own, and the callbacks it is given
    // call back into that file's state.
    const part = try compiler.compileWhere(&x, src, "board.tsx", .{ .parts = true });
    // One container, generic over the state's type: everything inside names
    // it as `S`, so the caller's own `State` is what these functions take.
    try testing.expect(has(part, "pub fn parts(comptime S: type) type {"));
    try testing.expect(has(part, "pub const TaskRow_Props = struct {"));
    try testing.expect(has(part, "onToggle: Callback = .{},"));
    try testing.expect(has(part, "onRemove: CallbackTask = .{},"));
    try testing.expect(has(part, "pub fn TaskRow(s: *S, c: *ui.Context, p: TaskRow_Props) void {"));
    try testing.expect(has(part, "p.onToggle.call(s, c);"));
    try testing.expect(has(part, "f: ?*const fn (ctx: ?*const anyopaque, s: *S, c: *ui.Context) void = null,"));
    // It has no state of its own, and no view: the file that calls it has.
    try testing.expect(!has(part, "pub const State"));
    try testing.expect(!has(part, "pub fn view"));
}

test "a view calls a component from another .tsx through its module" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const io = std.Io.Threaded.global_single_threaded.io();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const board =
        \\import { Row, Text } from "nanoui";
        \\interface Task { id: number; title: string }
        \\function TaskRow({ task }: { task: Task }) {
        \\  return <Row class="items-center"><Text>{task.title}</Text></Row>;
        \\}
    ;
    try tmp.dir.writeFile(io, .{ .sub_path = "board.tsx", .data = board });
    const dir = try std.fmt.allocPrint(x.a, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    const app =
        \\import { Column } from "nanoui";
        \\import { Task, TaskRow } from "./board";
        \\function App() {
        \\  return (
        \\    <Column class="gap-2">
        \\      <TaskRow task={{ id: 1, title: "Milk" }} />
        \\    </Column>
        \\  );
        \\}
    ;
    const unit = try compiler.compileUnit(&x, app, "App.tsx", .{ .io = io, .dir = dir });
    // The part is a module of its own, and the call goes through it.
    try testing.expect(has(unit.code, "const board = @import(\"board.zig\").parts(State);"));
    try testing.expect(has(unit.code, "pub const Task = board.Task;"));
    try testing.expect(has(unit.code, "board.TaskRow(s, c, .{ .task = Task{ .id = 1, .title = \"Milk\" } });"));
    // And the file it came from is handed on to be compiled too.
    try testing.expectEqual(@as(usize, 1), unit.parts.len);
    try testing.expectEqualStrings("board", unit.parts[0].alias);
}

test "a part has no state of its own: a signal is the view's" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const src =
        \\import { Column, Text } from "nanoui";
        \\function Board() {
        \\  const n = signal(0);
        \\  return <Column><Text>{n()}</Text></Column>;
        \\}
    ;
    try testing.expectError(error.Syntax, compiler.compileWhere(&x, src, "board.tsx", .{ .parts = true }));
    try testing.expect(has(x.msg, "a signal is declared by the view, not by a part: pass it in as a prop"));
}

test "a Segmented on a number signal holds the choice's place, not its words" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, "import { signal, View, Segmented } from \"nanoui\";\n" ++
        "function App() {\n" ++
        "  const tab = signal(0);\n" ++
        "  return <View><Segmented value={tab()} options={[\"Day\", \"Week\"]} /></View>;\n" ++
        "}\n", "test.tsx");
    // `opts[chosen]` is a string: writing it into an i32 was the bug.
    try testing.expect(has(out, "if (ui.segmented(c, opts, &chosen)) s.tab = @as(i32, @intCast(chosen));"));
    try testing.expect(!has(out, "s.tab = opts[chosen]"));
}
