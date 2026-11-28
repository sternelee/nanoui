//! `TextView`, `Link`, `HoverCard`, `OtpInput` and `AlertDialog`: the five
//! elements that are not widgets of the framework's — a document drawn by
//! `ui.markdown`, a press target drawn by `ui.pressable` and underlined by a
//! span, a panel the pointer rests to open, a row of cells over a string, and
//! the kit's dialog with one button. And what each refuses, by name.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");

const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

const head = "import { signal, View, Column, Text, TextView, Link, HoverCard, OtpInput, AlertDialog, TextField } from \"nanoui\";\n";

/// Whether `lines` are written in this order, each after the one before.
fn inOrder(out: []const u8, lines: []const []const u8) bool {
    var from: usize = 0;
    for (lines) |line| {
        const found = std.mem.indexOfPos(u8, out, from, line) orelse return false;
        from = found + line.len;
    }
    return true;
}

test "a text view is its Markdown, drawn by ui.markdown in the box it publishes" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const doc = signal(\"# Plan\");\n" ++
        "  return <TextView text={doc()} />;\n" ++
        "}", "test.tsx");
    // The string, once: the box's words and the document are the same text.
    try testing.expect(has(out, "const doc1 = tsxStr(c, s.doc);"));
    // The document is spans, not one string the framework names, so the box it
    // is drawn in is what a screen reader reads.
    try testing.expect(has(out, "const d2 = ui.div(c).column();"));
    try testing.expect(has(out, "ui.access.describe(c, d2.index, .{ .role = .static_text, .label = doc1 });"));
    // Plain: 14, wrapped, and the Markdown parser's own defaults.
    try testing.expect(has(out, "ui.markdown.view(c, doc1, .{ .size = 14, .wrap = true }, .{});"));
    try testing.expect(inOrder(out, &.{
        "const doc1 = tsxStr(c, s.doc);",
        "const d2 = ui.div(c).column();",
        "defer d2.end();",
        "ui.access.describe(c, d2.index,",
        "ui.markdown.view(c, doc1,",
    }));
}

test "a link is the accent's press target, underlined by a span" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const p = signal(0);\n" ++
        "  return <Link onPress={() => p.set(1)}>Open the docs</Link>;\n" ++
        "}", "test.tsx");
    // Its children are its words, drawn in a pressable of its own.
    try testing.expect(has(out, "const words1 = tsxStr(c, \"Open the docs\");"));
    try testing.expect(has(out, "const d2 = ui.pressable(c, .{}, null);"));
    // `TextStyle` has no underline, but a span does: the words are one span of
    // them, in the accent's colour.
    try testing.expect(has(out, "ui.richText(c, words1, &.{.{ .start = 0, .end = @intCast(words1.len), .underline = true }}, .{ .size = 14, .color = c.theme.accent });"));
    // A pressable is a box: it is closed before its press is read.
    try testing.expect(inOrder(out, &.{
        "const d2 = ui.pressable(c, .{}, null);",
        "ui.richText(c, words1,",
        "c.end();",
        "if (d2.clicked) {",
        "s.p = 1;",
    }));
    // A link with nothing to press still draws its words.
    var y = case.ctx();
    const quiet = try compiler.compile(&y, head ++
        "function App() {\n" ++
        "  return <Link>Just words</Link>;\n" ++
        "}", "test.tsx");
    try testing.expect(has(quiet, "_ = ui.pressable(c, .{}, null);"));
    try testing.expect(!has(quiet, ".clicked)"));
}

test "a hover card opens once the pointer has rested, and shuts when it leaves" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <HoverCard placement=\"bottom-start\" width={260} content={<Column class=\"gap-2\"><Text>More</Text></Column>}>\n" ++
        "    <Text>Docs</Text>\n" ++
        "  </HoverCard>;\n" ++
        "}", "test.tsx");
    // The popover's shape: a row round the trigger, whose `Interaction` is the
    // anchor and the hover both.
    try testing.expect(has(out, "const hov1 = ui.div(c).row();"));
    try testing.expect(has(out, "const over2 = hov1.interaction();"));
    try testing.expect(has(out, "ui.text(c, tsxStr(c, \"Docs\"), .{});"));
    try testing.expect(has(out, "hov1.end();"));
    // The pointer's rest climbs to 1 in `delay` seconds, and the card is open
    // from then until the pointer leaves: the context keeps whether it is.
    try testing.expect(has(out, "const open3 = c.state(bool, \"hovercard_open\");"));
    try testing.expect(has(out, "const rested4 = motion.number(c, \"hovercard_rested\", if (over2.hovered) 1 else 0, if (over2.hovered) .{ .tween = .{ .duration = 0.4, .ease = .linear } } else .instant);"));
    try testing.expect(has(out, "open3.* = over2.hovered and rested4 >= 0.999;"));
    // The panel is the kit's, placed by the trigger's rect.
    try testing.expect(has(out, "const kit = nanoui.kit;"));
    try testing.expect(has(out, "if (kit.popover(c, \"tsx_popover_0\", open3, over2.rect, .{ .placement = .bottom_start, .width = 260 })) |pop5| {"));
    // And the content is drawn inside it, where a child is.
    try testing.expect(inOrder(out, &.{
        "if (kit.popover(c, \"tsx_popover_0\"",
        "defer pop5.end();",
        "const d6 = ui.div(c).column().gap(8);",
        "defer d6.end();",
        "ui.text(c, tsxStr(c, \"More\"), .{});",
    }));
    // A delay of its own is the number of seconds it waits.
    var y = case.ctx();
    var short = try compiler.compile(&y, head ++
        "function App() {\n" ++
        "  return <HoverCard delay={0.15} content={<Text>a</Text>}><Text>b</Text></HoverCard>;\n" ++
        "}", "test.tsx");
    _ = &short;
    try testing.expect(has(short, ".{ .duration = 0.15, .ease = .linear }"));
}

test "an otp input draws a cell a character of the string it is given" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const code = signal(\"\");\n" ++
        "  return <OtpInput value={code()} length={6} />;\n" ++
        "}", "test.tsx");
    // The signal is read as the string it holds, six cells unless it says.
    try testing.expect(has(out, "const code1 = s.code;"));
    try testing.expect(has(out, "const d2 = ui.div(c).row().gap(8);"));
    try testing.expect(has(out, "for (0..6) |at4| {"));
    // A cell is 36 by 44, rounded and bordered, and a byte of the string is in
    // it, in mono. A cell past the end of the string is empty.
    try testing.expect(has(out, "const d3 = ui.div(c).w(36).h(44).itemsCenter().justifyCenter().rounded(8).border(c.theme.border);"));
    try testing.expect(has(out, "ui.text(c, tsxSlice(code1, @intCast(at4), @intCast(at4 + 1)), .{ .mono = true, .size = 16 });"));
    try testing.expect(inOrder(out, &.{
        "const d2 = ui.div(c).row().gap(8);",
        "defer d2.end();",
        "for (0..6) |at4| {",
        "const d3 = ui.div(c).w(36).h(44)",
        "ui.text(c, tsxSlice(code1,",
    }));
    // Six is the default, and any other count is the one the view writes.
    var y = case.ctx();
    const four = try compiler.compile(&y, head ++
        "function App() {\n" ++
        "  const code = signal(\"\");\n" ++
        "  return <OtpInput value={code()} length={4} />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(four, "for (0..4) |at"));
}

test "an otp input whose signal is a buffer takes the typing in a field" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const code = signal(\"\");\n" ++
        "  return <View>\n" ++
        "    <TextField value={code()} />\n" ++
        "    <OtpInput value={code()} />\n" ++
        "  </View>;\n" ++
        "}", "test.tsx");
    // A `TextField` has made the signal a buffer, so the cells read its text
    // and a field under them takes the typing: the cells alone cannot.
    try testing.expect(has(out, "const code3 = s.code.text();"));
    try testing.expect(has(out, "const d7 = ui.div(c).column().gap(6);"));
    try testing.expect(has(out, "const d4 = ui.div(c).row().gap(8);"));
    try testing.expect(has(out, "_ = ui.textField(c, &s.code, .{ .bare = true, .mono = true, .width = .{ .px = 256 } });"));
    // The row is ended before the field, so the field is under the cells.
    try testing.expect(inOrder(out, &.{
        "const d4 = ui.div(c).row().gap(8);",
        "ui.text(c, tsxSlice(code3,",
        "d4.end();",
        "_ = ui.textField(c, &s.code, .{ .bare = true",
    }));
}

test "an alert dialog is the kit's dialog with one button" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const sure = signal(false);\n" ++
        "  return <AlertDialog open={sure()} title=\"Delete?\" message=\"This cannot be undone.\" ok=\"Delete\" onOk={() => sure.set(false)} />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(out, "const kit = nanoui.kit;"));
    // Its message is the dialog's description, and `cancel` is empty: the
    // alert's own word is the only button.
    try testing.expect(has(out, "if (kit.dialog(c, \"tsx_dialog_0\", &s.sure, .{ .title = \"Delete?\", .description = \"This cannot be undone.\", .ok = \"Delete\", .cancel = \"\" })) |dlg1| {"));
    // What the button did is read after `end` has closed the panel.
    try testing.expect(has(out, "switch (dlg1.end()) {"));
    try testing.expect(inOrder(out, &.{
        "switch (dlg1.end()) {",
        ".ok => {",
        "s.sure = false;",
        "else => {},",
    }));
    // A dialog with no answer but Escape has no cancel to say, and no handler
    // means nothing is written when OK is pressed.
    var y = case.ctx();
    const bare = try compiler.compile(&y, head ++
        "function App() {\n" ++
        "  const sure = signal(false);\n" ++
        "  return <AlertDialog open={sure()} title=\"Sure?\" />;\n" ++
        "}", "test.tsx");
    try testing.expect(has(bare, ".{ .title = \"Sure?\", .cancel = \"\" }"));
    try testing.expect(has(bare, ".ok => {},"));
}

test "a text view takes text, and refuses a class or children of its own" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <TextView />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <TextView> needs text={doc()}: the Markdown it draws"));
    try testing.expectEqual(@as(u32, 3), x.line);
    // Its words are a string, and the parser is the framework's: an element or
    // a number where the document goes is not one.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(1);\n  return <TextView text={n()} />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <TextView>'s text is a string: text={doc()}"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const doc = signal(\"a\");\n  return <TextView text={doc()}>hi</TextView>;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <TextView> is empty: it draws the Markdown of its text"));
    try testing.expectEqual(@as(u32, 4), x.line);
    // A class belongs to a box: a document has none of its own.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const doc = signal(\"a\");\n  return <TextView text={doc()} class=\"text-sm\" />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <TextView>: it draws a document of its own: put it in a <Column class=\"…\">"));
    try testing.expectEqual(@as(u32, 4), x.line);
}

test "a link's href is refused by name: the framework has no way to open one" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <Link href=\"https://example.com\">Open the docs</Link>;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "the framework has no way to open one: give onPress"));
    try testing.expectEqual(@as(u32, 3), x.line);
    // And the prop it does take is the only one.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const p = signal(0);\n  return <Link onPress={() => p.set(1)} accent>Open</Link>;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "<Link> takes onPress"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const p = signal(0);\n  return <Link onPress={() => p.set(1)} class=\"text-sm\">Open</Link>;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Link>: it draws words of its own: put a class on what wraps it"));
}

test "a hover card wraps one element, and its content is an element" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <HoverCard><Text>a</Text></HoverCard>;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <HoverCard> needs content={<Column …>…</Column>}: the panel it opens"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const c = \"a\";\n  return <HoverCard content={c}><Text>a</Text></HoverCard>;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <HoverCard>'s content is an element: content={<Column …>…</Column>}"));
    try testing.expectEqual(@as(u32, 4), x.line);
    // One element is what the pointer rests on.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <HoverCard content={<Text>a</Text>}></HoverCard>;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <HoverCard> wraps one element: what the pointer rests on"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <HoverCard content={<Text>a</Text>}>hi</HoverCard>;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <HoverCard> wraps one element: what the pointer rests on"));
    // A class is the trigger's, or the content's: the panel is the kit's.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <HoverCard content={<Text>a</Text>} class=\"p-2\"><Text>b</Text></HoverCard>;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <HoverCard>: put it on what opens it, or on content"));
}

test "an otp input's value is a string signal, and it draws its own cells" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <OtpInput />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "an <OtpInput> needs value={code()}: the string signal its cells show"));
    try testing.expectEqual(@as(u32, 3), x.line);
    // A value that is not a signal read, and a signal that is not a string.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <OtpInput value=\"123456\" />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "an <OtpInput>'s value is a signal read: value={code()}"));
    try testing.expectEqual(@as(u32, 3), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const n = signal(0);\n  return <OtpInput value={n()} />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'n' holds a number: <OtpInput>'s value is a string"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const who = signal(0);\n  return <OtpInput value={who} />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "an <OtpInput>'s value is a signal read"));
    // Its cells are its own, and how many of them is a whole number.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const code = signal(\"\");\n  return <OtpInput value={code()}>1</OtpInput>;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "an <OtpInput> is empty: it draws its cells"));
    try testing.expectEqual(@as(u32, 4), x.line);
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const code = signal(\"\");\n  return <OtpInput value={code()} length=\"six\" />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "length is a whole number: length={6}"));
}

test "an alert dialog's words are props, not children" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const sure = signal(false);\n  return <AlertDialog open={sure()} title=\"Delete?\">This cannot be undone.</AlertDialog>;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "an <AlertDialog> is empty: its words are title and message"));
    try testing.expectEqual(@as(u32, 4), x.line);
    // There is no second button, so a word for one is not a prop it takes.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const sure = signal(false);\n  return <AlertDialog open={sure()} title=\"Delete?\" cancel=\"Keep\" />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "<AlertDialog> takes open, title, message, ok and onOk"));
    try testing.expectEqual(@as(u32, 4), x.line);
    // The signal it is open by, and a handler that is a function.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  return <AlertDialog title=\"Delete?\" />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "<AlertDialog> needs open={name()}: the signal that shows it"));
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++ "function App() {\n  const sure = signal(false);\n  return <AlertDialog open={sure()} title=\"Delete?\" onOk />;\n}\n", "test.tsx"));
    try testing.expect(has(x.msg, "an <AlertDialog>'s onOk is a function: onOk={() => …}"));
}
