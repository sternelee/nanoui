//! `kit.dock_area`: panels as tabs, drawn by the engine under it.
const std = @import("std");
const testing = std.testing;
const ui = @import("../ui/ui.zig");
const kit = @import("kit.zig");

const panels = [_]kit.dock_area.Panel{ .{ .title = "Editor" }, .{ .title = "Outline" } };

const App = struct {
    dock: kit.dock_area.Area = .{},

    /// What a panel holds: the kit draws the tabs from the dock's own titles.
    fn content(_: *App, c: *ui.Context, panel: kit.dock_area.PanelId) void {
        ui.text(c, if (panel == 0) "editor body" else "outline body", .{});
    }

    fn view(a: *App, c: *ui.Context) void {
        a.dock.view(c, &panels, .{}, a, kit.dock_area.Hooks(App, App.content));
    }
};

test "a dock draws a tab a panel, and the one it shows under them" {
    var a: App = .{};
    var t: ui.Tester = undefined;
    try t.init(testing.allocator, .init(&a, App.view), .{ .width = 500, .height = 320 });
    defer t.deinit();
    t.settle(2);
    // Every panel is a tab; the first is the one shown.
    try testing.expect(t.hasText("Editor"));
    try testing.expect(t.hasText("Outline"));
    try testing.expect(t.hasText("editor body"));
    try testing.expect(!t.hasText("outline body"));
    try testing.expectEqual(@as(?kit.dock_area.PanelId, 0), a.dock.shown());

    // A press on the other tab shows its panel instead.
    try t.clickText("Outline");
    t.settle(1);
    try testing.expectEqual(@as(?kit.dock_area.PanelId, 1), a.dock.shown());
    try testing.expect(t.hasText("outline body"));
    try testing.expect(!t.hasText("editor body"));
}
