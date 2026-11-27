//! The toaster's own tests: `<Toaster>`, the stack it draws and the state it
//! lives in, and `toast(…)`, the push onto it — what each writes, and what
//! each refuses, by name and by line.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");

const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

const head = "import { signal, View, Button, Toaster } from \"nanoui\";\n";

test "a Toaster is the stack's corner, its width and its glass, then the drawing" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <View>\n" ++
        "    <Toaster corner=\"top-left\" width={300} glass />\n" ++
        "  </View>;\n" ++
        "}", "test.tsx");
    // The stack is `kit`'s, so `kit` is named in the preamble.
    try testing.expect(has(out, "const kit = nanoui.kit;"));
    // A hyphen is the enum's underscore, and the number is written as it is.
    try testing.expect(has(out, "s.toasts.corner = .top_left;"));
    try testing.expect(has(out, "s.toasts.width = 300;"));
    try testing.expect(has(out, "s.toasts.glass = true;"));
    // What it names is set first; the drawing is last in the frame.
    const drawn = std.mem.indexOf(u8, out, "s.toasts.view(c);").?;
    for ([_][]const u8{ "s.toasts.corner = .top_left;", "s.toasts.width = 300;", "s.toasts.glass = true;" }) |set| {
        try testing.expect(std.mem.indexOf(u8, out, set).? < drawn);
    }
    // A bare Toaster sets nothing: the kit's defaults are the stack's.
    var y = case.ctx();
    const bare = try compiler.compile(&y, head ++
        "function App() {\n" ++
        "  return <View><Toaster /></View>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(bare, "s.toasts.view(c);"));
    try testing.expect(!has(bare, "s.toasts.corner ="));
    try testing.expect(!has(bare, "s.toasts.width ="));
    try testing.expect(!has(bare, "s.toasts.glass ="));
}

test "a Toaster's four corners are names, and glass is on or off" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const on = signal(false);\n" ++
        "  return <View>\n" ++
        "    <Toaster corner=\"bottom-right\" glass={false} />\n" ++
        "    <Toaster corner=\"bottom-left\" glass={on()} />\n" ++
        "  </View>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "s.toasts.corner = .bottom_right;"));
    try testing.expect(has(out, "s.toasts.corner = .bottom_left;"));
    try testing.expect(has(out, "s.toasts.glass = false;"));
    try testing.expect(has(out, "s.toasts.glass = s.on;"));

    var y = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&y, head ++ "function App() {\n  return <Toaster corner=\"middle\" />;\n}", "test.tsx"));
    try testing.expect(has(y.msg, "'middle' is not a corner: top-right, bottom-right, bottom-left or top-left"));
    try testing.expectEqual(@as(u32, 3), y.line);
    try testing.expectError(error.Syntax, compiler.compile(&y, head ++ "function App() {\n  return <Toaster corner={1} />;\n}", "test.tsx"));
    try testing.expect(has(y.msg, "corner is a name here: corner=\"top-right\""));
}

test "a Toaster's width is a whole number, and its glass a flag" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Toaster width=\"wide\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "width is a whole number: width={340}"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const w = 340;\n  return <Toaster width={w} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "width is a whole number: width={340}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Toaster glass={3} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "glass is on or off: glass alone, or glass={on}"));
}

test "a Toaster is empty, takes no class, and takes no other prop" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Toaster>hi</Toaster>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Toaster> is empty: it draws the toast stack"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Toaster class=\"p-4\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Toaster>: say width={340} instead"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Toaster className=\"p-4\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'className' on a <Toaster>: say width={340} instead"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Toaster position=\"top\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Toaster> takes corner, width and glass"));
}

test "the state keeps a toaster only in a file that uses one" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <View><Toaster /></View>;\n" ++
        "}", "test.tsx");
    // The field is the kit's, its allocator the state's, and the state is
    // written to even though nothing else in the file is.
    try testing.expect(has(out, "    toasts: kit.toast.Toaster = .{ .gpa = undefined },\n"));
    try testing.expect(has(out, "var s: State = .{ .gpa = gpa };\n        s.toasts.gpa = gpa;\n"));
    // Its memory is the state's too: freed where the state is.
    try testing.expect(has(out, "pub fn deinit(s: *State) void {\n        s.toasts.deinit();\n    }"));
    try testing.expect(has(out, "        s.toasts.deinit();"));

    // A file without one is the state it was: no field, no toaster, no `var`.
    var y = case.ctx();
    const plain = try compiler.compile(&y, head ++
        "function App() {\n" ++
        "  const n = signal(2);\n" ++
        "  return <View><Button onPress={() => n.set(n() + 1)}>go</Button></View>;\n" ++
        "}", "test.tsx");
    try testing.expect(!has(plain, "toasts"));
    try testing.expect(!has(plain, "kit.toast"));
    try testing.expect(has(plain, "const s: State = .{ .gpa = gpa };"));
    try testing.expect(has(plain, "pub fn deinit(s: *State) void {\n        _ = s;\n    }"));
}

test "a toast(…) is a push: its title, and the message and status it is given" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const draft = signal(\"\");\n" ++
        "  function save() { toast(\"Saved\"); }\n" ++
        "  function add() {\n" ++
        "    toast(\"Added\", draft());\n" ++
        "    toast(\"Added\", \"Buy milk\", \"success\");\n" ++
        "  }\n" ++
        "  return <View><Toaster /><Button onPress={save}>x</Button><Button onPress={add}>y</Button></View>;\n" ++
        "}", "test.tsx");
    // One argument is the title alone.
    try testing.expect(has(out, "s.toasts.push(.{ .title = \"Saved\" });"));
    // A message is a string the frame holds as much as a literal.
    try testing.expect(has(out, "s.toasts.push(.{ .title = \"Added\", .message = s.draft });"));
    try testing.expect(has(out, "s.toasts.push(.{ .title = \"Added\", .message = \"Buy milk\", .status = .success });"));
    // A push needs a stack in the state, and the kit's type for it.
    try testing.expect(has(out, "const kit = nanoui.kit;"));
    try testing.expect(has(out, "toasts: kit.toast.Toaster"));
}

test "a toast's status is one of the five names" {
    var case = Case.init();
    defer case.arena.deinit();
    for ([_][]const u8{ "neutral", "info", "success", "warning", "danger" }) |status| {
        var y = case.ctx();
        const src = try std.fmt.allocPrint(case.arena.allocator(), "{s}function App() {{\n  function go() {{ toast(\"a\", \"b\", \"{s}\"); }}\n  return <View><Toaster /><Button onPress={{go}}>x</Button></View>;\n}}", .{ head, status });
        const out = try compiler.compile(&y, src, "test.tsx");
        const pushed = try std.fmt.allocPrint(case.arena.allocator(), ".status = .{s} }})", .{status});
        try testing.expect(has(out, pushed));
    }
}

test "a toast with no Toaster still pushes: the stack is simply never drawn" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  function clear() { toast(\"Cleared\", \"Every task is gone.\", \"warning\"); }\n" ++
        "  return <View><Button onPress={clear}>x</Button></View>;\n" ++
        "}", "test.tsx");
    // The push is written where the function is, and the state keeps a stack
    // for it; nothing draws it, since the file writes no Toaster.
    try testing.expect(has(out, "s.toasts.push(.{ .title = \"Cleared\", .message = \"Every task is gone.\", .status = .warning });"));
    try testing.expect(has(out, "toasts: kit.toast.Toaster"));
    try testing.expect(!has(out, "s.toasts.view(c);"));
}

test "a toast is refused by name: no title, too many, and words that are not strings" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  function go() { toast(); }\n  return <View><Button onPress={go}>x</Button></View>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "toast(…) needs a title: toast(\"Saved\")"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  function go() { toast(\"a\", \"b\", \"success\", \"c\"); }\n  return <View><Button onPress={go}>x</Button></View>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "toast(…) takes a title, a message and a status: toast(\"Added\", \"Buy milk\", \"success\")"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  function go() { toast(2); }\n  return <View><Button onPress={go}>x</Button></View>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a toast's title is a string: toast(\"Saved\")"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  function go() { toast(\"a\", 2); }\n  return <View><Button onPress={go}>x</Button></View>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a toast's message is a string: toast(\"Added\", \"Buy milk\")"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  function go() { toast(\"a\", \"b\", 2); }\n  return <View><Button onPress={go}>x</Button></View>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a toast's status is one of five names, written as a string"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  function go() { toast(\"a\", \"b\", \"loud\"); }\n  return <View><Button onPress={go}>x</Button></View>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'loud' is not a status: neutral, info, success, warning or danger"));
    try testing.expectEqual(@as(u32, 3), x.line);
}
