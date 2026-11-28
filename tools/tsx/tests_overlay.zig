//! `Menu` and `Popover`, the two elements something opens by what it wraps:
//! the row round the trigger, the `Interaction` the panel is placed by, the
//! click that flips the signal, the call the kit is given and — for a menu —
//! the list its items are. And what each refuses, by name and by line.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");

const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

const head = "import { signal, useState, View, Text, Column, Menu, Popover } from \"nanoui\";\n";

/// Whether `lines` are written in this order, each after the one before.
fn inOrder(out: []const u8, lines: []const []const u8) bool {
    var from: usize = 0;
    for (lines) |line| {
        const found = std.mem.indexOfPos(u8, out, from, line) orelse return false;
        from = found + line.len;
    }
    return true;
}

test "a menu is a row round its trigger, and one call placed by it" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const m = signal(false);\n" ++
        "  const at = signal(0);\n" ++
        "  return <Menu open={m()} items={[{ label: \"Rename\" }]} onSelect={(i) => at.set(i)}>\n" ++
        "    <Text class=\"text-sm\">Options</Text>\n" ++
        "  </Menu>;\n" ++
        "}", "test.tsx");
    // The panel is the kit's, so `kit` is named in the preamble.
    try testing.expect(has(out, "const kit = nanoui.kit;"));
    // A row of its own round the trigger, whose `Interaction` is the anchor.
    try testing.expect(has(out, "const mnu1 = ui.div(c).row();"));
    try testing.expect(has(out, "const over2 = mnu1.interaction();"));
    // The trigger is drawn in that row, which is ended before the panel is.
    try testing.expect(has(out, "ui.text(c, tsxStr(c, \"Options\"), .{ .size = 14 });"));
    try testing.expect(has(out, "mnu1.end();"));
    // A click on the row flips the signal the menu is open by.
    try testing.expect(has(out, "if (over2.clicked) s.m = !s.m;"));
    // The list is the kit's own type, which no array literal of a view names.
    try testing.expect(has(out, "const items3: []const kit.MenuItem = &.{ .{ .label = \"Rename\" } };"));
    try testing.expect(has(out, "if (kit.menu(c, \"tsx_menu_0\", &s.m, over2.rect, items3, .{})) |at4| {"));
    // The item chosen is what the handler is given, as a number.
    try testing.expect(has(out, "s.at = @as(i32, @intCast(at4));"));
    // In that order: the row, the anchor, the trigger, its end, the click, the
    // list, the call and what the chosen item does.
    try testing.expect(inOrder(out, &.{
        "const mnu1 = ui.div(c).row();",
        "const over2 = mnu1.interaction();",
        "ui.text(c, tsxStr(c, \"Options\")",
        "mnu1.end();",
        "if (over2.clicked) s.m = !s.m;",
        "const items3: []const kit.MenuItem",
        "if (kit.menu(c, \"tsx_menu_0\"",
        "s.at = @as(i32, @intCast(at4));",
    }));
}

test "a popover is the same row, and its own call with the props it takes" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const p = signal(false);\n" ++
        "  return <Popover open={p()} placement=\"bottom-start\" width={240} padding={8} gap={4}\n" ++
        "      dismissable={false} glass content={<Text>Anything</Text>}>\n" ++
        "    <Text>Filters</Text>\n" ++
        "  </Popover>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "const pop1 = ui.div(c).row();"));
    try testing.expect(has(out, "const over2 = pop1.interaction();"));
    try testing.expect(has(out, "ui.text(c, tsxStr(c, \"Filters\"), .{});"));
    try testing.expect(has(out, "pop1.end();"));
    try testing.expect(has(out, "if (over2.clicked) s.p = !s.p;"));
    // `bottom-start` is the enum's `bottom_start`, and each prop is its field.
    try testing.expect(has(out, "if (kit.popover(c, \"tsx_popover_0\", &s.p, over2.rect, .{ .placement = .bottom_start, .width = 240, .padding = 8, .gap = 4, .dismissable = false, .glass = true })) |pop3| {"));
    // A bare popover is the kit's own defaults.
    var y = case.ctx();
    const bare = try compiler.compile(&y, head ++
        "function App() {\n" ++
        "  const p = signal(false);\n" ++
        "  return <Popover open={p()} content={<Text>Anything</Text>}><Text>Filters</Text></Popover>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(bare, "if (kit.popover(c, \"tsx_popover_0\", &s.p, over2.rect, .{})) |pop3| {"));
}

test "a menu and a popover keep an id each, counted by element" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const m = signal(false);\n" ++
        "  const p = signal(false);\n" ++
        "  return <View>\n" ++
        "    <Menu open={m()} items={[{ label: \"a\" }]}><Text>one</Text></Menu>\n" ++
        "    <Menu open={m()} items={[{ label: \"b\" }]}><Text>two</Text></Menu>\n" ++
        "    <Popover open={p()} content={<Text>c</Text>}><Text>three</Text></Popover>\n" ++
        "    <Popover open={p()} content={<Text>d</Text>}><Text>four</Text></Popover>\n" ++
        "  </View>;\n" ++
        "}", "test.tsx");
    // The id is what the panel keeps its motion and its open list under, so two
    // of them on one screen must not share one.
    try testing.expect(has(out, "kit.menu(c, \"tsx_menu_0\""));
    try testing.expect(has(out, "kit.menu(c, \"tsx_menu_1\""));
    try testing.expect(has(out, "kit.popover(c, \"tsx_popover_0\""));
    try testing.expect(has(out, "kit.popover(c, \"tsx_popover_1\""));
    // A menu's count is not a popover's.
    try testing.expect(!has(out, "tsx_menu_2"));
    try testing.expect(!has(out, "tsx_popover_2"));
}

test "a click on the row round the trigger flips a field, or a local" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const m = signal(false);\n" ++
        "  const open = useState(false);\n" ++
        "  return <View>\n" ++
        "    <Menu open={m()} items={[{ label: \"a\" }]}><Text>one</Text></Menu>\n" ++
        "    <Menu open={open()} items={[{ label: \"b\" }]}><Text>two</Text></Menu>\n" ++
        "  </View>;\n" ++
        "}", "test.tsx");
    // A field of the state is written through `&s.m`; a local is a pointer
    // already, so it is handed over as it is and read with `.*`.
    try testing.expect(has(out, "if (over3.clicked) s.m = !s.m;"));
    try testing.expect(has(out, "_ = kit.menu(c, \"tsx_menu_0\", &s.m, over3.rect"));
    try testing.expect(has(out, "if (over6.clicked) open.* = !open.*;"));
    try testing.expect(has(out, "_ = kit.menu(c, \"tsx_menu_1\", open, over6.rect"));
}

test "a menu's items are the kit's list: three strings and three flags" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const m = signal(false);\n" ++
        "  return <Menu open={m()} items={[{ label: \"Copy\", icon: \"doc\", shortcut: \"⌘C\" },\n" ++
        "                                 { label: \"Paste\", disabled: true }, { separator: true },\n" ++
        "                                 { label: \"Delete\", danger: true }, { danger: false }]}>\n" ++
        "    <Text>x</Text>\n" ++
        "  </Menu>;\n" ++
        "}", "test.tsx");
    // The item's own order is kept: words first, then the flags it is given.
    try testing.expect(has(out, "const items3: []const kit.MenuItem = &.{ .{ .label = \"Copy\", .icon = \"doc\", .shortcut = \"⌘C\" }, .{ .label = \"Paste\", .disabled = true }, .{ .separator = true }, .{ .label = \"Delete\", .danger = true }, .{ .danger = false } };"));
    try testing.expect(has(out, "_ = kit.menu(c, \"tsx_menu_0\", &s.m, over2.rect, items3, .{});"));
    // No items is no list: the array says so itself.
    var y = case.ctx();
    const empty = try compiler.compile(&y, head ++
        "function App() {\n" ++
        "  const m = signal(false);\n" ++
        "  return <Menu open={m()} items={[]}><Text>x</Text></Menu>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(empty, "const items3: []const kit.MenuItem = &.{};"));
}

test "a menu hands onSelect the item chosen, and discards it when it is unread" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const m = signal(false);\n" ++
        "  return <Menu open={m()} items={[{ label: \"a\" }]} onSelect={(i) => m.set(false)}>\n" ++
        "    <Text>x</Text>\n" ++
        "  </Menu>;\n" ++
        "}", "test.tsx");
    // The item chosen is a `usize`, narrowed to the number a signal holds.
    try testing.expect(has(out, "if (kit.menu(c, \"tsx_menu_0\", &s.m, over2.rect, items3, .{})) |at4| {"));
    try testing.expect(has(out, "s.m = false;"));
    // A handler that never reads it would leave a capture Zig refuses.
    try testing.expect(has(out, "_ = at4;"));
    // No handler at all: the call is made for the click it pays attention to.
    var y = case.ctx();
    const quiet = try compiler.compile(&y, head ++
        "function App() {\n" ++
        "  const m = signal(false);\n" ++
        "  return <Menu open={m()} items={[{ label: \"a\" }]}><Text>x</Text></Menu>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(quiet, "_ = kit.menu(c, \"tsx_menu_0\", &s.m, over2.rect, items3, .{});"));
    try testing.expect(!has(quiet, "|at"));
    // A handler with no value at all is a typo, and is named as one.
    var z = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&z, head ++ "function App() {\n  const m = signal(false);\n  return <Menu open={m()} items={[{ label: \"a\" }]} onSelect><Text>x</Text></Menu>;\n}", "test.tsx"));
    try testing.expect(has(z.msg, "a <Menu>'s onSelect is a function: onSelect={(i) => …}"));
}

test "a popover's content is drawn inside the panel it opened" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const p = signal(false);\n" ++
        "  return <Popover open={p()} content={<Column class=\"gap-2 p-2\"><Text class=\"text-sm\">Anything</Text></Column>}>\n" ++
        "    <Text>Filters</Text>\n" ++
        "  </Popover>;\n" ++
        "}", "test.tsx");
    // The element is drawn inside the panel, where a child is drawn, and the
    // panel is ended after it.
    try testing.expect(inOrder(out, &.{
        "if (kit.popover(c, \"tsx_popover_0\"",
        "defer pop3.end();",
        "const d4 = ui.div(c).column().gap(8).p(8);",
        "defer d4.end();",
        "ui.text(c, tsxStr(c, \"Anything\"), .{ .size = 14 });",
    }));
    // An element used as a value is refused everywhere else, and `emit_expr`'s
    // rule is the one it was: the exception lives at the prop alone.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const x = <Text>a</Text>;\n" ++
        "  return <View>{x}</View>;\n" ++
        "}", "test.tsx"));
    try testing.expect(has(x.msg, "an element is written as a child or returned, not used as a value"));
    try testing.expectEqual(@as(u32, 3), x.line);
}

test "a menu's props are refused by name, and so is what it wraps" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    // A class belongs to the trigger: the panel is the kit's.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  return <Menu open={m()} items={[{ label: \"a\" }]} class=\"p-2\"><Text>x</Text></Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Menu>: put it on what opens it: the panel is the kit's"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  return <Menu open={m()} items={[{ label: \"a\" }]} className=\"p-2\"><Text>x</Text></Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'className' on a <Menu>"));
    // A prop it does not take is a typo, refused by the list it does take.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  return <Menu open={m()} items={[{ label: \"a\" }]} position=\"top\"><Text>x</Text></Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Menu> takes open, items, placement, width, glass and onSelect"));
    try testing.expectEqual(@as(u32, 4), x.line);
    // One element, since that is what opens it.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  return <Menu open={m()} items={[{ label: \"a\" }]}></Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Menu> wraps one element: what opens it"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  return <Menu open={m()} items={[{ label: \"a\" }]}><Text>x</Text><Text>y</Text></Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Menu> wraps one element: what opens it"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  return <Menu open={m()} items={[{ label: \"a\" }]}>hi</Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Menu> wraps one element: what opens it"));
    // Its signal, its width and its glass are what the kit's call takes.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Menu items={[{ label: \"a\" }]}><Text>x</Text></Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Menu> needs open={name()}: the signal that shows it"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  return <Menu open={m()} items={[{ label: \"a\" }]} width=\"wide\"><Text>x</Text></Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "width is a whole number: width={220}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  return <Menu open={m()} items={[{ label: \"a\" }]} glass={3}><Text>x</Text></Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "glass is on or off: glass alone, or glass={on}"));
    // The index is what an `onSelect` is given, so it takes one.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  return <Menu open={m()} items={[{ label: \"a\" }]} onSelect={() => m.set(false)}><Text>x</Text></Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "this handler takes the widget's new value"));
}

test "a menu's items are refused item by item, at the line they are on" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const open = "function App() {\n  const m = signal(false);\n  return <Menu open={m()} items={";
    const shut = "}><Text>x</Text></Menu>;\n}";
    // The list itself: written out where the menu is, not held elsewhere.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  return <Menu open={m()}><Text>x</Text></Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Menu>'s items are written out: items={[{ label: \"Rename\" }]}"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  const names: string[] = [\"a\"];\n  return <Menu open={m()} items={names}><Text>x</Text></Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Menu>'s items are written out"));
    try testing.expectEqual(@as(u32, 5), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  const more: string[] = [\"a\"];\n  return <Menu open={m()} items={[...more]}><Text>x</Text></Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Menu>'s items are written one by one: no spread in them"));
    // An item is an object, with the fields the kit's own type has.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ open ++ "[{ label: \"a\" }, 2]" ++ shut, "test.tsx"));
    try testing.expect(has(x.msg, "each of a <Menu>'s items is an object: { label: \"Rename\" }"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ open ++ "[{ ...{ label: \"a\" } }]" ++ shut, "test.tsx"));
    try testing.expect(has(x.msg, "a <Menu>'s item is written out: no spread in one"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ open ++ "[\n    { label: \"a\" },\n    { checks: true }\n  ]" ++ shut, "test.tsx"));
    try testing.expect(has(x.msg, "'checks' is not a menu item's field: label, icon, shortcut, danger, disabled or separator"));
    try testing.expectEqual(@as(u32, 6), x.line);
    // A checkmark is the kit's, but which of an item's two states it says is
    // not written yet: it says so, rather than guessing.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ open ++ "[\n    { label: \"a\", checked: true }\n  ]" ++ shut, "test.tsx"));
    try testing.expect(has(x.msg, "a menu item's checked is not written here"));
    try testing.expectEqual(@as(u32, 5), x.line);
    // Its words are words, its flags are on or off.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ open ++ "[\n    { label: 2 }\n  ]" ++ shut, "test.tsx"));
    try testing.expect(has(x.msg, "a menu item's label is a string literal"));
    try testing.expectEqual(@as(u32, 5), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ open ++ "[\n    { label: \"a\", danger: 1 }\n  ]" ++ shut, "test.tsx"));
    try testing.expect(has(x.msg, "a menu item's danger is on or off: danger: true"));
    try testing.expectEqual(@as(u32, 5), x.line);
}

test "a popover takes content, and refuses what is not an element" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const open = "function App() {\n  const p = signal(false);\n  return <Popover open={p()} content={";
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const p = signal(false);\n  return <Popover open={p()}><Text>x</Text></Popover>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Popover> needs content={<Column …>…</Column>}: what it shows"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const p = signal(false);\n  const c = \"a\";\n  return <Popover open={p()} content={c}><Text>x</Text></Popover>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Popover>'s content is an element: content={<Column …>…</Column>}"));
    try testing.expectEqual(@as(u32, 5), x.line);
    // A prop it does not take is a typo, refused by the list it does take.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ open ++ "<Text>a</Text>} corner=\"top\"><Text>x</Text></Popover>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Popover> takes open, content, placement, width, padding, gap, dismissable and glass"));
    // A class is the trigger's, or the content's.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const p = signal(false);\n  return <Popover open={p()} content={<Text>a</Text>} class=\"p-2\"><Text>x</Text></Popover>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Popover>: put it on what opens it, or on content"));
    try testing.expectEqual(@as(u32, 4), x.line);
    // And one element opens it, as a menu has one.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ open ++ "<Text>a</Text>}></Popover>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Popover> wraps one element: what opens it"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ open ++ "<Text>a</Text>}><Text>x</Text><Text>y</Text></Popover>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Popover> wraps one element: what opens it"));
    // Every prop is the kit's own: a number, a flag, or one of its names.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ open ++ "<Text>a</Text>} padding=\"wide\"><Text>x</Text></Popover>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "padding is a whole number: padding={12}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ open ++ "<Text>a</Text>} dismissable={3}><Text>x</Text></Popover>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "dismissable is on or off: dismissable alone, or dismissable={on}"));
}

test "a placement is a name, and a hyphen is the enum's underscore" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const m = signal(false);\n" ++
        "  return <View>\n" ++
        "    <Menu open={m()} items={[{ label: \"a\" }]} placement=\"top-end\"><Text>x</Text></Menu>\n" ++
        "    <Popover open={m()} placement=\"right\" content={<Text>c</Text>}><Text>y</Text></Popover>\n" ++
        "  </View>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, ".{ .placement = .top_end });"));
    try testing.expect(has(out, ".{ .placement = .right })) |pop7| {"));
    // One of the eight, or it says which.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  return <Menu open={m()} items={[{ label: \"a\" }]} placement=\"above\"><Text>x</Text></Menu>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'above' is not a placement: top, bottom, left, right, top-start, top-end, bottom-start or bottom-end"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const m = signal(false);\n  return <Popover open={m()} placement={1} content={<Text>c</Text>}><Text>x</Text></Popover>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "placement is a name here: placement=\"top\""));
}

test "an Overlay is what it holds, over a dimmed window, shut by a press" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const prelude = "import { signal, Text, Overlay } from \"nanoui\";\n";
    const out = try compiler.compile(&x, prelude ++
        "function App() {\n" ++
        "  const panel = signal(false);\n" ++
        "  return <Overlay open={panel()} width={280}><Text>In it</Text></Overlay>;\n" ++
        "}\n", "test.tsx");
    // Only while it is open, and Escape writes the signal it was given.
    try testing.expect(has(out, "if (s.panel) {"));
    try testing.expect(has(out, "if (c.shortcut(.{ .key = ui.Shortcut.escape })) s.panel = false;"));
    // The dimming is the window's, on a layer over everything.
    try testing.expect(has(out, ".fixed().offset(0, 0).w(c.size.w).h(c.size.h)"));
    try testing.expect(has(out, ".layer(20).occlude()"));
    // A press on the dimming shuts it; the panel itself blocks one.
    try testing.expect(has(out, ".clicked) s.panel = false;"));
    try testing.expect(has(out, ".w(280).p(16)"));
    try testing.expect(has(out, "ui.text(c, tsxStr(c, \"In it\"), .{});"));
    // Not dismissable: the press is not read.
    const kept = try compiler.compile(&x, prelude ++
        "function App() {\n" ++
        "  const panel = signal(false);\n" ++
        "  return <Overlay open={panel()} dismissable={false}><Text>x</Text></Overlay>;\n" ++
        "}\n", "test.tsx");
    try testing.expect(!has(kept, ".clicked) s.panel = false;"));
    // And what it cannot do says so.
    try testing.expectError(error.Syntax, compiler.compile(&x, prelude ++
        "function App() {\n" ++
        "  const panel = signal(false);\n" ++
        "  return <Overlay open={panel()} class=\"p-4\"><Text>x</Text></Overlay>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Overlay>: say width={360} instead"));
}
