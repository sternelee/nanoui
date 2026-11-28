//! The layout elements' own tests: what a `Scroll`, a `SafeArea`, a `Toolbar`
//! and a `TitleBar` write — the boxes they are made of, the role a reader gets
//! of a toolbar, the title a bar draws before its controls — and what each
//! refuses, by name, at the prop's line.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");

const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

const layout_head = "import { signal, Scroll, SafeArea, Toolbar, TitleBar, Text, Button } from \"nanoui\";\n";

/// Where a piece of the output starts, for the order of two of them.
fn at(out: []const u8, needle: []const u8) usize {
    return std.mem.indexOf(u8, out, needle).?;
}

test "a Scroll is a column that scrolls, with its class's calls, and its children in it" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, layout_head ++
        "function App() {\n" ++
        "  return <Scroll class=\"gap-2 p-4\"><Text class=\"text-sm\">welcome</Text></Scroll>;\n" ++
        "}", "test.tsx");
    // A column, and vertical scrolling: the class's gap and padding after it.
    try testing.expect(has(out, "const d1 = ui.div(c).column().scrollY().gap(8).p(16);"));
    // What is in it, inside its block, so it is what scrolls.
    try testing.expect(has(out, "        defer d1.end();\n" ++
        "        ui.text(c, tsxStr(c, \"welcome\"), .{ .size = 14 });\n" ++
        "    }\n"));
    // No role: a scroll region is not a list, and nothing else a reader knows
    // fits it.
    try testing.expect(!has(out, "ui.access.describe"));
}

test "a SafeArea is padded by the system's insets, and a class comes after" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, layout_head ++
        "function App() {\n" ++
        "  return <SafeArea class=\"gap-1 p-2\"><Text>hi</Text></SafeArea>;\n" ++
        "}", "test.tsx");
    // The safe area's padding first, then the class's own: `p-2` replaces it,
    // as a class does on any box.
    try testing.expect(has(out, "const d1 = ui.div(c).safeArea().gap(4).p(8);"));
    try testing.expect(has(out, "        ui.text(c, tsxStr(c, \"hi\"), .{});\n"));
}

test "a Toolbar is a row of its controls, and one group to a reader" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, layout_head ++
        "function App() {\n" ++
        "  return <Toolbar class=\"gap-3\"><Button>Add</Button></Toolbar>;\n" ++
        "}", "test.tsx");
    // As wide as what it is in, its items centred, a small gap and padding of
    // its own, and the class's gap after them.
    try testing.expect(has(out, "const d1 = ui.div(c).row().wFull().itemsCenter().gap(2).px(3).py(2).gap(12);"));
    // One stop for a reader: a group, described before what it holds.
    try testing.expect(has(out, "ui.access.describe(c, d1.index, .{ .role = .group });"));
    try testing.expect(at(out, "ui.access.describe(c, d1.index") < at(out, "ui.button(c, \"Add\", .{})"));
}

test "a TitleBar is its title, a spacer, then the app's trailing controls" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, layout_head ++
        "function App() {\n" ++
        "  return <TitleBar title=\"Tasks\"><Button variant=\"ghost\">Done</Button></TitleBar>;\n" ++
        "}", "test.tsx");
    // A row across the window, its leading edge kept clear of the window's
    // three buttons.
    try testing.expect(has(out, "const d1 = ui.div(c).row().wFull().itemsCenter().gap(2).px(3).py(2).pl(78);"));
    // The title: 15 points, semibold.
    try testing.expect(has(out, "ui.text(c, tsxStr(c, \"Tasks\"), .{ .size = 15, .weight = .semibold });"));
    // The title, then the spacer that pushes the controls to the trailing
    // edge, then the controls.
    try testing.expect(has(out, "ui.spacer(c);"));
    try testing.expect(at(out, "ui.text(c, tsxStr(c, \"Tasks\")") < at(out, "ui.spacer(c);"));
    try testing.expect(at(out, "ui.spacer(c);") < at(out, "ui.button(c, \"Done\", .{ .variant = .ghost })"));
}

test "a TitleBar with no title draws only its controls, at the trailing edge" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, layout_head ++
        "function App() {\n" ++
        "  return <TitleBar><Button>Done</Button></TitleBar>;\n" ++
        "}", "test.tsx");
    try testing.expect(!has(out, "ui.text(c, tsxStr(c, \"Tasks\")"));
    try testing.expect(has(out, "        ui.spacer(c);\n" ++
        "        _ = ui.button(c, \"Done\", .{});\n" ++
        "    }\n"));
}

test "a Scroll refuses a prop it does not take, by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, layout_head ++
        "function App() {\n" ++
        "  return <Scroll rtl>x</Scroll>;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "<Scroll> takes class"));
}

test "a SafeArea refuses a prop it does not take, by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, layout_head ++
        "function App() {\n" ++
        "  return <SafeArea inset>x</SafeArea>;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "<SafeArea> takes class"));
}

test "a Toolbar refuses a prop it does not take, by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, layout_head ++
        "function App() {\n" ++
        "  return <Toolbar vertical><Button>x</Button></Toolbar>;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "<Toolbar> takes class"));
}

test "a TitleBar refuses a prop it does not take, by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, layout_head ++
        "function App() {\n" ++
        "  return <TitleBar heading=\"Tasks\" />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "<TitleBar> takes class and title"));
}

test "a TitleBar's title is a string" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, layout_head ++
        "function App() {\n" ++
        "  return <TitleBar title={5} />;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "title is a string: title=\"Tasks\""));
}

test "a Scroll's bar is always, or macOS's overlay one" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { Scroll, Text } from \"nanoui\";\n";
    const overlay = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Scroll scrollbar=\"overlay\"><Text>x</Text></Scroll>;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(overlay, ".scrollY().scrollbar(.{ .overlay = c.theme.muted })"));
    const always = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Scroll scrollbar=\"always\"><Text>x</Text></Scroll>;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(always, ".scrollY().scrollbar(.always)"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Scroll scrollbar=\"sometimes\"><Text>x</Text></Scroll>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'sometimes' is not a scrollbar: always or overlay"));
}

test "a SplitView keeps its children for the wide window, its content always" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { Column, Text, SplitView } from \"nanoui\";\n";
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <SplitView width={200} breakpoint={600} height={180}\n" ++
        "           content={<Column><Text>stays</Text></Column>}>\n" ++
        "    <Text>sidebar</Text>\n" ++
        "  </SplitView>;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(out, "var split"));
    try testing.expect(has(out, "kit.split.begin(c, .{ .width = 200, .breakpoint = 600, .height = .{ .px = 180 } })"));
    // The children are the sidebar, and go inside the wide branch only.
    try testing.expect(has(out, "if (split"));
    try testing.expect(has(out, "tsxStr(c, \"sidebar\")"));
    // Then the content, after the band, and the columns are closed.
    try testing.expect(has(out, "kit.split.middle(&split"));
    try testing.expect(has(out, "tsxStr(c, \"stays\")"));
    try testing.expect(has(out, ".end();"));
    // A SplitView keeps something: content is the element that does not fold.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <SplitView width={200}><Text>x</Text></SplitView>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <SplitView> needs content={"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <SplitView content=\"main\"><Text>x</Text></SplitView>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <SplitView>'s content is an element"));
}

test "a NavStack draws the page under a header, and the chevron pops it" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { Text, NavStack, signal } from \"nanoui\";\n";
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const depth = signal(2);\n" ++
        "  return <NavStack title=\"Message\" depth={depth()} height={200} onBack={() => depth.set(1)}>\n" ++
        "    <Text>page body</Text>\n" ++
        "  </NavStack>;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(out, "var nav"));
    try testing.expect(has(out, "kit.nav_stack.begin(c, .{ .title = \"Message\", .depth = @as(usize, @intCast(s.depth)), .height = .{ .px = 200 } })"));
    // The page is what it wraps, and the chevron is read before it closes.
    try testing.expect(has(out, "tsxStr(c, \"page body\")"));
    try testing.expect(has(out, "if (nav"));
    try testing.expect(has(out, "s.depth = 1;"));
    try testing.expect(has(out, ".end();"));
    // Without a depth it is the root, and it says so when given something else.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const t = signal(\"x\");\n" ++
        "  return <NavStack title=\"x\" depth={t()}><Text>x</Text></NavStack>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "depth is a number, not a string"));
}

test "a DockArea is its panels, and a content arrow that draws each" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { Column, Text, DockArea } from \"nanoui\";\n";
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <DockArea panels={[{ title: \"Editor\" }, { title: \"Outline\" }]} height={220}\n" ++
        "           content={(p) => <Column><Text>{p === 0 ? \"one\" : \"two\"}</Text></Column>} />;\n" ++
        "}\n", "test.tsx");
    // The panels are the dock's, the content is a function of the panel.
    try testing.expect(has(out, "const panels"));
    try testing.expect(has(out, "[]const kit.dock_area.Panel = &.{ .{ .title = \"Editor\" }, .{ .title = \"Outline\" } }"));
    try testing.expect(has(out, "s.dock.view(c, panels"));
    try testing.expect(has(out, "kit.dock_area.Hooks(State, DockApp.content)"));
    // The state keeps the dock, and the arrow is a file-scope function of it.
    try testing.expect(has(out, "dock: kit.dock_area.Area = .{},"));
    try testing.expect(has(out, "const DockApp = struct {"));
    try testing.expect(has(out, "pub fn content(s: *State, c: *ui.Context, panel: kit.dock_area.PanelId) void {"));
    try testing.expect(has(out, "(if (panel == 0) \"one\" else \"two\")"));
    // A panel is a title, the content is an arrow, and a dock takes no children.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <DockArea panels={[{ name: \"x\" }]} content={(p) => <Column />} />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a panel needs title=\"Editor\": the tab's words"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <DockArea panels={[{ title: \"x\" }]} content=\"a\" />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <DockArea>'s content is an arrow"));
}

test "a DockArea's content is the file's, so it cannot read a component's props" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const head = "import { Column, Text, DockArea } from \"nanoui\";\n";
    // Inside a component the arrow would read `p.name`, which is not in scope
    // where the content is written: refused by name, not as an unknown name.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function Panel({ name }: { name: string }) {\n" ++
        "  return <DockArea panels={[{ title: \"A\" }]} content={(p) => <Column><Text>{name}</Text></Column>} />;\n" ++
        "}\n" ++
        "function App() {\n" ++
        "  return <Panel name=\"x\" />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <DockArea>'s content is written once for the file, so it reads signals, not a component's props"));
}
