//! Calendar, DatePicker and TimeField: a day is a `"YYYY-MM-DD"` string and a
//! time a `"HH:MM"` one, because the framework has no date type of its own.
const std = @import("std");
const testing = std.testing;
const compiler = @import("main.zig");
const harness = @import("harness.zig");
const Case = harness.Case;
const has = harness.has;

const head = "import { signal, Calendar, DatePicker, TimeField } from \"nanoui\";\n";

test "a Calendar is a month of cells, and the day the signal holds is its own" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const day = signal(\"2026-11-28\");\n" ++
        "  return <Calendar value={day()} />;\n" ++
        "}\n", "test.tsx");
    // The month paged to is the context's, so paging does not write the day.
    try testing.expect(has(out, "c.state([2]i32, \"cal_month\")"));
    // The maths a grid needs is written into the preamble, once.
    try testing.expect(has(out, "fn tsxDaysIn("));
    try testing.expect(has(out, "fn tsxFirstWeekday("));
    try testing.expect(has(out, "fn tsxDate("));
    // A cell is a press that writes its day.
    try testing.expect(has(out, "s.day.set(") or has(out, "s.setDay("));
    try testing.expect(has(out, "tsxDate("));
    // The seven weekday initials head the grid.
    try testing.expect(has(out, "\"S\"") and has(out, "\"S\""));
}

test "a DatePicker opens the same grid under a field" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const day = signal(\"\");\n" ++
        "  return <DatePicker value={day()} placeholder=\"Due\" width={200} />;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(out, "c.state(bool, \"dp_open\")"));
    try testing.expect(has(out, "ui.pressable(c,"));
    try testing.expect(has(out, "\"Due\""));
    try testing.expect(has(out, "if (open"));
}

test "a TimeField steps the minutes of the day it holds" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    const out = try compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const at = signal(\"09:30\");\n" ++
        "  return <TimeField value={at()} step={30} />;\n" ++
        "}\n", "test.tsx");
    try testing.expect(has(out, "tsxTime("));
    try testing.expect(has(out, "@mod("));
    try testing.expect(has(out, "{d:0>2}:{d:0>2}"));
    try testing.expect(has(out, "kit.button(c, \"−\""));
}

test "a date element's value is a string signal of its own, and says so" {
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  return <Calendar value=\"2026-11-28\" />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "value is the signal it edits: value={name()}"));
    // A field's buffer is not the string these write.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const day = signal(\"\");\n" ++
        "  return <Column><TextField value={day()} /><Calendar value={day()} /></Column>;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "is a TextField's buffer"));
    // And a step is a whole number of minutes.
    try testing.expectError(error.Syntax, compiler.compile(&x, head ++
        "function App() {\n" ++
        "  const at = signal(\"09:30\");\n" ++
        "  return <TimeField value={at()} step={0} />;\n" ++
        "}\n", "test.tsx"));
    try testing.expect(has(x.msg, "step"));
}
