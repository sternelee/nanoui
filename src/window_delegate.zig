//! The NSWindowDelegate callbacks (`Window.delegate`): what AppKit tells a
//! window's delegate, routed to the `Window` it belongs to. Split out of
//! window.zig to keep each file within the repository's 600-line limit.
const objc = @import("objc.zig");
const Window = @import("window.zig").Window;
const Surface = @import("window.zig").Surface;
const Lights = @import("window_lights.zig").Lights;

pub fn occlusionChanged(self_obj: objc.Object, _: objc.SEL, _: objc.Object) callconv(.c) void {
    const w = objc.getZig(Window, self_obj) orelse return;
    if (w.surface) |s| s.occlusionChanged();
    if (objc.msg(objc.NSUInteger, w.nswindow, "occlusionState", .{}) & 2 == 0) w.app.wentAway();
}

pub fn screenChanged(self_obj: objc.Object, _: objc.SEL, _: objc.Object) callconv(.c) void {
    const w = objc.getZig(Window, self_obj) orelse return;
    if (w.surface) |s| s.screenChanged();
}

/// The title bar's views moved, or are about to be left where AppKit put them.
pub fn lightsMoved(self_obj: objc.Object, _: objc.SEL, _: objc.Object) callconv(.c) void {
    const w = objc.getZig(Window, self_obj) orelse return;
    const l = if (w.lights) |*l| l else return;
    if (l.placing or l.pending) return;
    l.pending = true;
    l.place(w.nswindow);
    // Frame notifications can arrive halfway through AppKit's layout; its
    // remaining writes can undo the synchronous placement of the last button.
    // Retain the delegate, not Window: teardown clears its Zig pointer.
    _ = objc.retain(self_obj);
    objc.dispatchMain(self_obj, finishLightsLayout);
}

pub fn finishLightsLayout(ctx: ?*anyopaque) callconv(.c) void {
    const delegate: objc.Object = @ptrCast(ctx orelse return);
    defer objc.release(delegate);
    const w = objc.getZig(Window, delegate) orelse return;
    if (w.lights) |*l| {
        l.pending = false;
        l.place(w.nswindow);
    }
}

pub fn didResize(self_obj: objc.Object, _: objc.SEL, _: objc.Object) callconv(.c) void {
    const w = objc.getZig(Window, self_obj) orelse return;
    if (w.lights) |*l| l.place(w.nswindow);
    if (w.on_resize) |cb| cb.func(cb.ctx, w);
}

pub fn didMove(self_obj: objc.Object, _: objc.SEL, _: objc.Object) callconv(.c) void {
    const w = objc.getZig(Window, self_obj) orelse return;
    if (w.on_move) |cb| cb.func(cb.ctx, w);
}

pub fn willFullScreen(self_obj: objc.Object, _: objc.SEL, _: objc.Object) callconv(.c) void {
    const w = objc.getZig(Window, self_obj) orelse return;
    if (w.surface) |s| {
        s.updateGeometry();
        s.frame();
    }
}

pub fn fullScreenChanged(self_obj: objc.Object, _: objc.SEL, _: objc.Object) callconv(.c) void {
    const w = objc.getZig(Window, self_obj) orelse return;
    if (w.on_fullscreen) |cb| cb.func(cb.ctx, w);
    const w2 = objc.getZig(Window, self_obj) orelse return;
    if (w2.lights) |*l| l.place(w2.nswindow);
    if (w2.surface) |s| {
        s.updateGeometry();
        s.frame();
    }
}

pub fn keyChanged(self_obj: objc.Object, _: objc.SEL, _: objc.Object) callconv(.c) void {
    const w = objc.getZig(Window, self_obj) orelse return;
    if (w.lights) |*l| l.place(w.nswindow);
    if (w.title_bar == .popover and !w.isFocused()) {
        w.hide();
        w.resigned_at = CACurrentMediaTime();
    }
    if (w.on_key) |cb| cb.func(cb.ctx, w);
    const w2 = objc.getZig(Window, self_obj) orelse return;
    const s = w2.surface orelse return;
    const tok = s.token();
    @import("ui/surface_keys.zig").keyWindowChanged(s, w2.isFocused());
    if (!Surface.alive(tok)) return;
    if (s.visible()) s.requestFrame() else s.frame();
}

pub fn shouldClose(self_obj: objc.Object, _: objc.SEL, _: objc.Object) callconv(.c) objc.BOOL {
    const w = objc.getZig(Window, self_obj) orelse return objc.YES;
    const ask = w.should_close orelse return objc.YES;
    return if (ask.func(ask.ctx, w)) objc.YES else objc.NO;
}

pub fn yes(_: objc.Object, _: objc.SEL) callconv(.c) bool {
    return true;
}

/// A borderless window is placed on purpose (an island under the notch, a
/// tray panel): AppKit's own constraining pulls such a window off the
/// screen's top edge — below the camera housing — once it grows tall enough
/// to cover the notch. The frame it is given is the frame it keeps.
pub fn keepFrame(_: objc.Object, _: objc.SEL, frame: objc.CGRect, _: objc.Object) callconv(.c) objc.CGRect {
    return frame;
}

/// A borderless NSWindow can't become key or main unless its class says
/// so, and then it would take no keys.
pub const borderless_methods = [_]objc.Method{
    .{ .name = "canBecomeKeyWindow", .imp = &yes, .types = "B@:" },
    .{ .name = "canBecomeMainWindow", .imp = &yes, .types = "B@:" },
    .{ .name = "constrainFrameRect:toScreen:", .imp = &keepFrame, .types = "{CGRect={CGPoint=dd}{CGSize=dd}}@:{CGRect={CGPoint=dd}{CGSize=dd}}@" },
};

pub extern "c" fn CACurrentMediaTime() f64;

pub fn windowWillClose(self_obj: objc.Object, _: objc.SEL, _: objc.Object) callconv(.c) void {
    const w = objc.getZig(Window, self_obj) orelse return;
    w.teardown();
}
