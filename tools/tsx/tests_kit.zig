//! The kit's own tests: what an `Avatar`, an `AvatarGroup`, a `Tabs` and a
//! `Pagination` write — the call, the const a picture is, the colour a ring
//! is, the signal each binds — and what each refuses, by name and by line.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");

const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

const head = "import { signal, View, Avatar, AvatarGroup, Tabs, Pagination } from \"nanoui\";\n";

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
