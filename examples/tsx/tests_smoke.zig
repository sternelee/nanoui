//! The smoke screens: every element the compiler knows, drawn once, and the
//! screen still standing. What they prove is the thing the compiler's own tests
//! cannot — that a screen of them all lays out, takes a frame, and leaves no
//! box open (the framework panics on one). What they say about each element is
//! one string, so a missing widget is caught but a misdrawn one is not: that is
//! what the example's own presses are for.
//!
//! Three screens, not one: sixty elements is more than the line check allows in
//! a file. `Smoke.tsx` draws the primitives and the controls, `SmokeMore.tsx`
//! the overlays and the data, `SmokeDraw.tsx` the words, the dates, the drawing
//! and the layouts.
const std = @import("std");
const testing = std.testing;
const ui = @import("nanoui").ui;

/// Renders one screen, and says which of its words did not arrive.
fn screen(comptime mod: type, words: []const []const u8) !void {
    var s = mod.State.init(testing.allocator);
    defer s.deinit();
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&s, mod.view), .{ .width = 520, .height = 900 });
    defer t.deinit();
    t.settle(4);
    for (words) |w| {
        if (t.hasText(w)) continue;
        std.debug.print("\n[smoke] {s} is missing: {s}\n", .{ @typeName(mod), w });
        return error.TestUnexpectedResult;
    }
}

test "the primitives and the controls draw on one screen" {
    try screen(@import("Smoke.zig"), &.{
        "Toolbar",     "Smoke",     "SafeArea",   "View",   "Row",
        "3 left",      "Checked",   "Toggled",    "Inside", "First",
        "Collapsible", "Accordion", "2026-11-28",
    });
}

test "the overlays and the data draw on one screen" {
    // A dialog and a sheet are shut, a menu and a popover too: what is drawn
    // is their trigger, which is the room they take when they are not up.
    try screen(@import("SmokeMore.zig"), &.{
        "Hover", "Hover card", "Menu", "Popover", "src",
        "Name",  "One",        "Open", "Save",    "Task",
    });
}

test "the words, the drawing and the layouts draw on one screen" {
    try screen(@import("SmokeDraw.zig"), &.{
        "Content", "Side", "Page", "Page body", "Panel 0", "If", "a name", "row 0",
    });
}
