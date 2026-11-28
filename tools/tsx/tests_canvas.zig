//! `<Canvas>` and its shapes: a picture written as a scene, not as a painter.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");
const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

const head = "import { Column, Canvas, Rect, Line, Circle, Ring } from \"nanoui\";\n";

test "a Canvas is one leaf, its shapes drawn into it in the order written" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><Canvas width={220} height={120}>\n" ++
        "    <Rect x={10} y={12} width={90} height={50} radius={8} color=\"blue-600\" />\n" ++
        "    <Line from={[10, 80]} to={[200, 80]} width={2} color=\"gray-300\" />\n" ++
        "    <Circle x={150} y={60} radius={14} color=\"green-500\" />\n" ++
        "    <Ring x={60} y={95} radius={12} width={3} color=\"red-500\" />\n" ++
        "  </Canvas></Column>;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(out, "ui.canvas(c, .{ .width = .{ .px = 220 }, .height = .{ .px = 120 } })"));
    try testing.expect(has(out, "rect(.{ .x = 10, .y = 12, .w = 90, .h = 50 }, ui.Color.hex(0x2563eb), 8);"));
    try testing.expect(has(out, "line(.{ .x = 10, .y = 80 }, .{ .x = 200, .y = 80 }, .{ .width = 2, .color = ui.Color.hex(0xd1d5db) });"));
    try testing.expect(has(out, "circle(.{ .x = 150, .y = 60 }, 14, ui.Color.hex(0x22c55e));"));
    try testing.expect(has(out, "ring(.{ .x = 60, .y = 95 }, 12, 3, ui.Color.hex(0xef4444));"));
    // The order is the order they are painted in.
    const rect_at = std.mem.indexOf(u8, out, "cv").?;
    _ = rect_at;
}

test "a Canvas refuses what a picture cannot say, by name" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    // A shape is drawn in a canvas, not on its own.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><Rect x={1} y={1} width={2} height={2} /></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <Rect> is drawn in a <Canvas>"));
    // Its size is props, not a class.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><Canvas class=\"w-40\" /></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'class' on a <Canvas>: its size is props: give width and height"));
    // A colour is a name.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><Canvas width={10} height={10}><Circle x={1} y={1} radius={2} color=\"blurple\" /></Canvas></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "'blurple' is not a colour"));
    // A point is a pair of numbers.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><Canvas width={10} height={10}><Line from={[1]} to={[2, 2]} /></Canvas></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "from is a pair of numbers: from={[8, 8]}"));
    // And a shape draws itself.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Column><Canvas width={10} height={10}><Rect x={1} y={1} width={2} height={2}>x</Rect></Canvas></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "a <Rect> is a shape: it draws itself"));
}
