//! The kit's own tests: what an `Avatar`, an `AvatarGroup`, a `Tabs` and a
//! `Pagination` write — the call, the const a picture is, the colour a ring
//! is, the signal each binds — and what each refuses, by name and by line.
//! And the four that open and close: `Collapsible` and `Accordion` around
//! children, `Dialog` and `Sheet` over the page.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");

const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

const head = "import { signal, useState, View, Text, Avatar, AvatarGroup, Tabs, Pagination, Collapsible, Accordion, Dialog, Sheet } from \"nanoui\";\n";

test "an Avatar is one kit call: its picture an embedded const, its ring a colour" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "interface Board { owner: string; }\n" ++
        "function App() {\n" ++
        "  const b: Board = { owner: \"Ada\" };\n" ++
        "  return <View>\n" ++
        "    <Avatar name={b.owner} src=\"./ada.png\" size={28} ring=\"blue-600\" />\n" ++
        "    <Avatar name=\"Ada\" />\n" ++
        "  </View>;\n" ++
        "}", "test.tsx");
    // The avatars are `kit`'s, so `kit` is named in the preamble.
    try testing.expect(has(out, "const motion = ui.motion;\nconst kit = nanoui.kit;\n"));
    // The picture is a const, embedded when the app is built, named by the
    // `src` it came from — and the `name` is the key it is cached under.
    try testing.expect(has(out, "const tsx_asset_0 = @embedFile(\"./ada.png\");"));
    try testing.expect(has(out, "_ = kit.avatar(c, .{ .name = b.owner, .image = tsx_asset_0, .size = 28, .ring = ui.Color.hex(0x2563eb) });"));
    // A name alone: the initials on the colour the name picks.
    try testing.expect(has(out, "_ = kit.avatar(c, .{ .name = \"Ada\" });"));
}

test "an AvatarGroup is its names, in a row, with the size and the max" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <View>\n" ++
        "    <AvatarGroup names={[\"Ada\", \"Bob\", \"Cy\"]} size={24} max={3} />\n" ++
        "    <AvatarGroup names={[\"Ada\"]} />\n" ++
        "  </View>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "kit.avatarGroup(c, &.{ \"Ada\", \"Bob\", \"Cy\" }, .{ .size = 24, .max = 3 });"));
    try testing.expect(has(out, "kit.avatarGroup(c, &.{ \"Ada\" }, .{});"));
}

test "a Tabs over a string signal matches its items, the first when none does" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const filter = signal(\"Open\");\n" ++
        "  return <Tabs items={[\"All\", \"Open\", \"Done\"]} value={filter()} variant=\"pill\" size=\"sm\" />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "const items: []const []const u8 = &.{ \"All\", \"Open\", \"Done\" };"));
    // Nothing matching the signal is the first tab, so `chosen` starts at 0.
    try testing.expect(has(out, "var chosen: usize = 0;"));
    try testing.expect(has(out, "for (items, 0..) |o, at| {"));
    try testing.expect(has(out, "if (std.mem.eql(u8, s.filter, o)) {"));
    try testing.expect(has(out, "if (kit.tabs(c, items, &chosen, .{ .variant = .pill, .size = .sm })) {"));
    // A string the state owns is written back through its setter.
    try testing.expect(has(out, "s.setFilter(items[chosen]);"));
}

test "a Tabs over a union signal reads @tagName and writes tsxTag back" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "type Filter = \"all\" | \"open\";\n" ++
        "function App() {\n" ++
        "  const filter = signal<Filter>(\"all\");\n" ++
        "  return <Tabs items={[\"all\", \"open\"]} value={filter()} />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "if (std.mem.eql(u8, @tagName(s.filter), o)) {"));
    try testing.expect(has(out, "if (kit.tabs(c, items, &chosen, .{})) {"));
    try testing.expect(has(out, "s.filter = tsxTag(Filter, items[chosen]);"));
}

test "a Tabs over a number signal is the index, clamped to its items" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const at = signal(1);\n" ++
        "  return <Tabs items={[\"a\", \"b\"]} value={at()} />;\n" ++
        "}", "test.tsx");
    // A number is not matched against the items: it is the tab's own index.
    try testing.expect(has(out, "var chosen: usize = if (s.at < 0) 0 else @min(@as(usize, @intCast(s.at)), items.len - 1);"));
    try testing.expect(!has(out, "for (items, 0..) |o, at|"));
    try testing.expect(has(out, "s.at = @intCast(chosen);"));
}

test "a Pagination casts the page the signal holds in, and back after it" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const page = signal(0);\n" ++
        "  return <Pagination value={page()} pages={8} />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "var page: usize = @intCast(s.page);"));
    try testing.expect(has(out, "if (kit.pagination(c, &page, 8)) {"));
    try testing.expect(has(out, "s.page = @intCast(page);"));
    // How many pages is a number of the frame too: it is cast as well.
    var y = case.ctx();
    const many = try compiler.compile(&y, head ++
        "function App() {\n" ++
        "  const page = signal(0);\n" ++
        "  const total = 8;\n" ++
        "  return <Pagination value={page()} pages={total} />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(many, "if (kit.pagination(c, &page, @intCast(total))) {"));
}

test "a Tabs' and a Pagination's onChange run on the signal's new value" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const hits = signal(0);\n" ++
        "  const filter = signal(\"a\");\n" ++
        "  const page = signal(0);\n" ++
        "  return <View>\n" ++
        "    <Tabs items={[\"a\", \"b\"]} value={filter()} onChange={(v) => hits.update((n) => n + 1)} />\n" ++
        "    <Pagination value={page()} pages={4} onChange={(p) => hits.update((n) => n + 2)} />\n" ++
        "  </View>;\n" ++
        "}", "test.tsx");
    // Written back first, then the handler: the arrow sees the new value.
    const tab_wrote = std.mem.indexOf(u8, out, "s.setFilter(items[chosen]);").?;
    const tab_then = std.mem.indexOf(u8, out, "s.hits = (s.hits + 1);").?;
    try testing.expect(tab_then > tab_wrote);
    const page_wrote = std.mem.indexOf(u8, out, "s.page = @intCast(page);").?;
    const page_then = std.mem.indexOf(u8, out, "s.hits = (s.hits + 2);").?;
    try testing.expect(page_then > page_wrote);
    // One handler per widget, each inside the branch that wrote the signal.
    try testing.expectEqual(@as(usize, 2), std.mem.count(u8, out, "if (kit."));
}

test "each of the four is empty: it draws itself, and a class says what to use" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Avatar name=\"Ada\">hi</Avatar>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Avatar> is empty: it draws the person"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <AvatarGroup names={[\"Ada\"]}>hi</AvatarGroup>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <AvatarGroup> is empty: it draws the people"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Tabs items={[\"a\"]} value={n()}>hi</Tabs>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Tabs> is empty: it draws its tabs"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Pagination value={n()} pages={2}>hi</Pagination>;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Pagination> is empty: it draws its own buttons"));
    try testing.expectEqual(@as(u32, 3), x.line);
}

test "a class on one of the four names the prop that replaces it" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Avatar name=\"Ada\" class=\"p-4\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Avatar>: say size={28} instead"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <AvatarGroup names={[\"Ada\"]} className=\"gap-2\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'className' on a <AvatarGroup>: say size={24} instead"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Tabs items={[\"a\"]} value={n()} class=\"p-4\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Tabs>: say size=\"sm\" or variant=\"pill\" instead"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Pagination value={n()} pages={2} class=\"p-4\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Pagination>: it draws its own buttons"));
}

test "a variant, a size and a ring are names, refused by name when they are not" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(\"a\");\n  return <Tabs items={[\"a\"]} value={n()} variant=\"bedrock\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'bedrock' is not a variant: underline, pill, segmented, outline or glass"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(\"a\");\n  return <Tabs items={[\"a\"]} value={n()} size=\"xl\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'xl' is not a size: xs, sm, md or lg"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(\"a\");\n  return <Tabs items={[\"a\"]} value={n()} variant={n()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "variant is a name here: variant=\"underline\""));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Avatar name=\"Ada\" ring=\"blurple-500\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'blurple-500' is not a colour"));
    try testing.expectEqual(@as(u32, 3), x.line);
}

test "a prop these four don't take is refused, naming the ones they do" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Avatar name=\"Ada\" width={10} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Avatar> takes name, src, size and ring"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <AvatarGroup names={[\"Ada\"]} color=\"blue-600\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<AvatarGroup> takes names, size and max"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(\"a\");\n  return <Tabs items={[\"a\"]} value={n()} width={100} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Tabs> takes items, value, variant, size and onChange"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(0);\n  return <Pagination value={n()} pages={2} width={100} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Pagination> takes value, pages and onChange"));
}

test "what a Tabs and a Pagination bind, and the names they need, refused by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Tabs items={[\"a\"]} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Tabs> needs value={signal()}: the signal it edits"));
    try testing.expectEqual(@as(u32, 3), x.line);
    // A Tabs is one of its items: a boolean signal holds no choice at all.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const on = signal(false);\n  return <Tabs items={[\"a\"]} value={on()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Tabs>'s value signal holds a string, a union or a number, not a boolean"));
    // A page is a number counting from zero.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const name = signal(\"a\");\n  return <Pagination value={name()} pages={2} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'name' holds a string: <Pagination>'s value is a number"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const page = signal(0);\n  return <Pagination value={page()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Pagination> needs pages={8}: how many pages there are"));
    try testing.expectEqual(@as(u32, 4), x.line);
}

test "who an Avatar shows, and the names an AvatarGroup holds: refused by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Avatar />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Avatar> needs name=\"Ada\": who it shows"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const age = signal(3);\n  return <Avatar name={age()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Avatar>'s name is a string: name=\"Ada\", or name={t.owner}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <AvatarGroup />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<AvatarGroup> needs names={[\"a\", \"b\"]}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <AvatarGroup names={some} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <AvatarGroup>'s names are an array of strings: names={[\"Ada\", \"Bob\"]}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <AvatarGroup names={[]} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <AvatarGroup> needs at least one name"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(\"a\");\n  return <Tabs items={[...opts]} value={n()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Tabs>'s items are written out: a spread names no tab"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(\"a\");\n  return <Tabs items={[\"a\", 2]} value={n()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "a <Tabs>'s items are strings"));
}

test "a Collapsible is one kit call around its children, bound to the signal it opens by" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const show = signal(true);\n" ++
        "  return <Collapsible title=\"Filters\" open={show()}>\n" ++
        "    <Text>inside</Text>\n" ++
        "  </Collapsible>;\n" ++
        "}", "test.tsx");
    // The section is `kit`'s, so `kit` is named in the preamble.
    try testing.expect(has(out, "const kit = nanoui.kit;"));
    // The id is the compiler's own, the title is the section's, and the
    // signal is handed over as the pointer the section toggles.
    try testing.expect(has(out, "if (kit.collapsible(c, \"tsx_collapsible_0\", \"Filters\", &s.show)) |sec1| {"));
    // The children are drawn inside the section, which is ended after them.
    try testing.expect(has(out, "defer sec1.end();"));
    const ended = std.mem.indexOf(u8, out, "defer sec1.end();").?;
    const child = std.mem.indexOf(u8, out, "ui.text(c, tsxStr(c, \"inside\"), .{});").?;
    try testing.expect(child > ended);
}

test "a Collapsible's open is a useState local too: it is a pointer already" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const show = useState(false);\n" ++
        "  return <Collapsible title=\"Details\" open={show()}><Text>x</Text></Collapsible>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "const show = c.state(bool, \"show\");"));
    // No `&`: the local is the pointer.
    try testing.expect(has(out, "if (kit.collapsible(c, \"tsx_collapsible_0\", \"Details\", show)) |sec1| {"));
}

test "an Accordion round-trips the section it opens through a ?usize" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const section = signal(0);\n" ++
        "  return <Accordion title=\"Details\" index={0} value={section()}><Text>x</Text></Accordion>;\n" ++
        "}", "test.tsx");
    // -1 is every section closed, which is `null` to the widget.
    try testing.expect(has(out, "var open1: ?usize = if (s.section < 0) null else @intCast(s.section);"));
    try testing.expect(has(out, "if (kit.accordion(c, \"tsx_accordion_0\", \"Details\", 0, &open1)) |sec3| {"));
    try testing.expect(has(out, "defer sec3.end();"));
    // And back: the open section is the signal's number, or -1 for none.
    try testing.expect(has(out, "s.section = if (open1) |at2| @intCast(at2) else -1;"));
}

test "a Dialog's OK and Cancel reach onOk and onCancel, after it has closed" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const confirm = signal(false);\n" ++
        "  const kept = signal(0);\n" ++
        "  return <Dialog open={confirm()} title=\"Clear all tasks?\" ok=\"Clear\" cancel=\"Keep\" okVariant=\"danger\"\n" ++
        "      onOk={() => kept.set(1)} onCancel={() => kept.set(2)}>\n" ++
        "    <Text>gone</Text>\n" ++
        "  </Dialog>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "if (kit.dialog(c, \"tsx_dialog_0\", &s.confirm, .{ .title = \"Clear all tasks?\", .ok = \"Clear\", .cancel = \"Keep\", .ok_variant = .danger })) |dlg1| {"));
    // What the view puts in the dialog is drawn before its buttons are.
    try testing.expect(has(out, "ui.text(c, tsxStr(c, \"gone\"), .{});"));
    try testing.expect(has(out, "switch (dlg1.end()) {"));
    for ([_][]const u8{ ".ok => {", ".cancel => {", ".none => {},", "s.kept = 1;", "s.kept = 2;" }) |line| {
        try testing.expect(has(out, line));
    }
    // `.ok` and `.cancel` are the buttons' answers; the handlers run inside.
    const ok = std.mem.indexOf(u8, out, ".ok => {").?;
    const wrote_one = std.mem.indexOf(u8, out, "s.kept = 1;").?;
    const cancel = std.mem.indexOf(u8, out, ".cancel => {").?;
    const wrote_two = std.mem.indexOf(u8, out, "s.kept = 2;").?;
    try testing.expect(wrote_one > ok and wrote_one < cancel);
    try testing.expect(wrote_two > cancel);
}

test "a Dialog's props are its words, its width, its buttons and its two flags" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const confirm = signal(false);\n" ++
        "  return <Dialog open={confirm()} title=\"Clear all tasks?\" description=\"This cannot be undone.\"\n" ++
        "      width={520} ok=\"Clear\" cancel=\"Keep\" overlayClosable closeButton><Text>x</Text></Dialog>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, ".description = \"This cannot be undone.\", .width = 520, .ok = \"Clear\", .cancel = \"Keep\", .overlay_closable = true, .close_button = true"));
    // A flag is on or off either way round.
    var y = case.ctx();
    const off = try compiler.compile(&y, head ++
        "function App() {\n" ++
        "  const confirm = signal(false);\n" ++
        "  return <Dialog open={confirm()} overlayClosable={false} closeButton={false}><Text>x</Text></Dialog>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(off, "if (kit.dialog(c, \"tsx_dialog_0\", &s.confirm, .{ .overlay_closable = false, .close_button = false })) |dlg1| {"));
}

test "a Sheet is one kit call: its side, its size and its title, over its children" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const panel = signal(false);\n" ++
        "  return <Sheet open={panel()} side=\"left\" size={280} title=\"Task\">\n" ++
        "    <Text>detail</Text>\n" ++
        "  </Sheet>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "if (kit.sheet(c, \"tsx_sheet_0\", &s.panel, .{ .side = .left, .size = 280, .title = \"Task\" })) |panel1| {"));
    try testing.expect(has(out, "defer panel1.end();"));
    try testing.expect(has(out, "ui.text(c, tsxStr(c, \"detail\"), .{});"));
    // Its defaults are the kit's: nothing is written for what it was not given.
    var y = case.ctx();
    const bare = try compiler.compile(&y, head ++
        "function App() {\n" ++
        "  const panel = signal(false);\n" ++
        "  return <Sheet open={panel()}><Text>x</Text></Sheet>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(bare, "if (kit.sheet(c, \"tsx_sheet_0\", &s.panel, .{})) |panel1| {"));
}

test "each of the four counts its own ids: two on one screen keep their state apart" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const a = signal(true);\n" ++
        "  const b = signal(false);\n" ++
        "  const section = signal(0);\n" ++
        "  return <View>\n" ++
        "    <Collapsible title=\"One\" open={a()}><Text>x</Text></Collapsible>\n" ++
        "    <Collapsible title=\"Two\" open={b()}><Text>x</Text></Collapsible>\n" ++
        "    <Accordion title=\"One\" index={0} value={section()}><Text>x</Text></Accordion>\n" ++
        "    <Dialog open={a()} title=\"One\"><Text>x</Text></Dialog>\n" ++
        "    <Dialog open={b()} title=\"Two\"><Text>x</Text></Dialog>\n" ++
        "    <Sheet open={a()} title=\"One\"><Text>x</Text></Sheet>\n" ++
        "    <Sheet open={b()} title=\"Two\"><Text>x</Text></Sheet>\n" ++
        "  </View>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "\"tsx_collapsible_0\", \"One\""));
    try testing.expect(has(out, "\"tsx_collapsible_1\", \"Two\""));
    // A counter of its own for each kind: the accordion is the first of its.
    try testing.expect(has(out, "\"tsx_accordion_0\", \"One\""));
    try testing.expect(has(out, "\"tsx_dialog_0\", &s.a"));
    try testing.expect(has(out, "\"tsx_dialog_1\", &s.b"));
    try testing.expect(has(out, "\"tsx_sheet_0\", &s.a"));
    try testing.expect(has(out, "\"tsx_sheet_1\", &s.b"));
}

test "a Dialog with no children is not an error: it draws its buttons alone" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const confirm = signal(false);\n" ++
        "  return <Dialog open={confirm()} title=\"Clear all tasks?\" ok=\"Clear\" />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "if (kit.dialog(c, \"tsx_dialog_0\", &s.confirm, .{ .title = \"Clear all tasks?\", .ok = \"Clear\" })) |dlg1| {"));
    // No children, no `.ok` handler: its answers lead nowhere, and say so.
    try testing.expect(has(out, ".none => {},"));
}

test "a class on the four that hold children names the prop to say instead" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Dialog open={n()} class=\"p-4\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Dialog>: say width={440} instead"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Sheet open={n()} className=\"p-4\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'className' on a <Sheet>: say size={360} or side=\"right\" instead"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Collapsible title=\"Details\" open={n()} class=\"p-4\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Collapsible>: say title=\"Details\" instead"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Accordion title=\"Details\" index={0} value={n()} class=\"p-4\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Accordion>: say title=\"Details\" instead"));
}

test "a width, a size or a flag on the four that hold children: refused by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Dialog open={n()} label=\"x\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Dialog> takes open, title, description, width, ok, cancel, okVariant, overlayClosable, closeButton, onOk and onCancel"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Sheet open={n()} width={200} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Sheet> takes open, side, size and title"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Collapsible title=\"Details\" open={n()} size={2} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Collapsible> takes title and open"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Accordion title=\"Details\" index={0} value={n()} open={n()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Accordion> takes title, index and value"));
}

test "an open that is not a signal is refused by name, and so is one of the wrong kind" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Dialog />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Dialog> needs open={name()}: the signal that shows it"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Sheet open={panel} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Sheet>'s open is the signal that shows it: open={name()}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Dialog open={missing()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'missing' is not a signal: <Dialog>'s open is a signal or a local of useState"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(1);\n  return <Dialog open={n()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'n' holds a number: <Dialog>'s open is a boolean"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(\"a\");\n  return <Accordion title=\"x\" index={0} value={n()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'n' holds a string: <Accordion>'s value is a number"));
}

test "a side and an okVariant are names, refused by name when they are not" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const o = signal(false);\n  return <Sheet open={o()} side=\"middle\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'middle' is not a side: left, right or bottom"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const o = signal(false);\n  return <Sheet open={o()} side={1} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "side is a name here: side=\"left\""));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const o = signal(false);\n  return <Dialog open={o()} okVariant=\"loud\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'loud' is not an okVariant: primary, secondary, ghost or danger"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const o = signal(false);\n  return <Dialog open={o()} okVariant={true} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "okVariant is a name here: okVariant=\"primary\""));
}

test "a number or a flag that is not one is refused by name, with what to write" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const o = signal(false);\n  return <Dialog open={o()} width=\"wide\" />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "width is a whole number: width={440}"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const o = signal(false);\n  const w = 360;\n  return <Sheet open={o()} size={w} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "size is a whole number: size={360}"));
    try testing.expectEqual(@as(u32, 5), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const o = signal(false);\n  return <Dialog open={o()} closeButton={3} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "closeButton is on or off: closeButton alone, or closeButton={on}"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(0);\n  return <Accordion title=\"x\" index={0.5} value={n()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "index is a whole number: index={0}"));
}

test "the words and the numbers an Accordion needs are refused by name when missing" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const o = signal(true);\n  return <Collapsible open={o()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Collapsible> needs title=\"Details\": what it is called"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(0);\n  return <Accordion title=\"x\" value={n()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Accordion> needs index={0}: which section of the set it is"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(0);\n  return <Accordion value={n()} index={0} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "<Accordion> needs title=\"Details\": what the section is called"));
    // A section is whole numbered: a float holds no section at all.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(0.5);\n  return <Accordion title=\"x\" index={0} value={n()} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "'n' holds an f32: an accordion's value is a whole number, signal(-1)"));
    // A title is words, not a number.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = 3;\n  const o = signal(false);\n  return <Dialog open={o()} title={n} />;\n}", "test.tsx"));
    try testing.expect(has(x.msg, "title is a string: title=\"Clear all tasks?\""));
}
