//! Boxes a screen is built in: the page's own scroll, the safe area the system
//! keeps clear, a toolbar and a title bar.
//!
//! Each is a `ui.div(c)` chain — the calls that make it what it is, then the
//! class's — with its children inside, as a `Tree` or a `Table` is drawn
//! (`emit_components.zig`): `ui.div(c).column().scrollY()`, a `defer … end()`
//! and the children between them. `Scroll` and `SafeArea` are boxes a `View`
//! could stand in for, and `emit_jsx.box` is that box; it is private to
//! `emit_jsx.zig`, and it also reads a `View`'s `motion` and `onPress`, which
//! none of these take, so the chain is built here instead.
//!
//! None of them takes text bits from a parent (a `layout.…` element is called
//! without them), so what a class says about text is the whole of what its
//! children inherit.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const emit = @import("emit.zig");
const pickers = @import("emit_pickers.zig");
const style = @import("style.zig");
const controls = @import("emit_controls.zig");

/// How a scroll box shows its bar.
const scrollbars = [_][]const u8{ "always", "overlay" };
const emit_jsx_mod = @import("emit_jsx.zig");

/// A `<TitleBar>`'s own prop: the words at its leading edge.
const title_props = [_][]const u8{"title"};

/// The room macOS keeps at a window's leading edge for its three buttons.
/// nanoui moves the traffic lights itself (`window_lights.zig`) but publishes
/// no inset for them: `Context.title_bar_height` is how tall the band is and
/// `Context.traffic_lights` only where the lights go, never how wide they are.
/// So a title bar leaves macOS's own 78 points for a title by hand, on every
/// platform — a bar that is not over a window's buttons just starts 78 points
/// in, as a toolbar with a leading icon would.
const window_buttons: f32 = 78;

/// A box of these elements, open: the name it is written under, and the text
/// its children inherit from it.
const Box = struct {
    name: []const u8,
    bits: style.TextBits,
};

/// The props a box of these elements takes: `class`, which the class table
/// reads, and the ones `says` lists. Anything else is refused by name, at the
/// prop, as a typo is.
fn boxProps(e: *emit.Emit, j: *ast.Jsx, known: []const []const u8, says: []const u8) diag.Error!void {
    for (j.props) |p| {
        if (emit.eq(p.name, "key") or emit.eq(p.name, "class") or emit.eq(p.name, "className")) continue;
        var taken = false;
        for (known) |k| if (emit.eq(k, p.name)) {
            taken = true;
        };
        if (!taken) return e.x.fail(p.line, "<{s}> takes {s}", .{ j.name, says });
    }
}

/// Opens the block a box of these elements is drawn in: `head`, the calls that
/// make it what it is, with the class's calls after it — as a class's are on
/// any box, so it can turn the box into a row, pad it, or tint it, and what it
/// says about padding is what stands. The caller closes it with `shut`.
fn open(e: *emit.Emit, j: *ast.Jsx, head: []const u8) diag.Error!Box {
    var chain: std.ArrayList(u8) = .empty;
    try chain.appendSlice(e.x.a, head);
    var bits: style.TextBits = .{};
    if (j.prop("class") orelse j.prop("className")) |v| {
        const cls = switch (v.kind) {
            .string => |s| s,
            else => return e.x.fail(v.line, "class is a string literal", .{}),
        };
        const st = try style.parse(e.x, cls, .box, j.line);
        bits = st.text;
        for (st.calls.items) |call| try chain.appendSlice(e.x.a, call);
        if (st.hover) |h| {
            try chain.appendSlice(e.x.a, try std.fmt.allocPrint(e.x.a, ".hover(ui.Color.hex(0x{x:0>6}))", .{h}));
        }
    }
    const name = try e.tempName("d");
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("const {s} = {s};", .{ name, chain.items });
    try e.line("defer {s}.end();", .{name});
    return .{ .name = name, .bits = bits };
}

/// The block a box was opened in, ended.
fn shut(e: *emit.Emit) diag.Error!void {
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// `<Scroll class="gap-2 p-4">…</Scroll>`: a column that scrolls vertically
/// when what is in it is taller than the room it has — a page, a list of
/// cards, a transcript.
///
/// It carries no role of its own. A scroll region is not a list — nothing in
/// it is a row of one — and every role a reader knows (`ui.access.Role`)
/// either claims what is inside it, which would read a whole page as one
/// element, or names what it holds, which would read as it is not. Left
/// undescribed, what is in it is read as it is; and `access.tree` already
/// keeps a scrolling box from being taken for a button.
pub fn scroll(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try boxProps(e, j, &.{ "scrollbar", "class" }, "class and scrollbar");
    // nsh's `<Scrollbar>` is this box's own bar: `always`, or macOS's overlay
    // one, which shows while it scrolls and fades after.
    const bar = if (j.prop("scrollbar")) |v| blk: {
        const name = try controls.nameOf(e, v, "scrollbar", &scrollbars, "always or overlay");
        break :blk if (std.mem.eql(u8, name, "overlay")) ".scrollbar(.{ .overlay = c.theme.muted })" else ".scrollbar(.always)";
    } else "";
    const head = try std.fmt.allocPrint(e.x.a, "ui.div(c).column().scrollY(){s}", .{bar});
    const box = try open(e, j, head);
    try emit_jsx_mod.children(e, j.children, box.bits);
    try shut(e);
}

/// `<SafeArea class="gap-2">…</SafeArea>`: a box padded clear of what the
/// system draws over the window — the status bar, the home indicator, the
/// screen's corners — so nothing in it lands under them. Zero on the desktop,
/// where the system draws nothing over a window's content.
///
/// A class is allowed and comes after, as it does on any box: `p-4` replaces
/// the safe area's padding rather than adding to it (`Div.safeArea` says as
/// much), which is what an app wants when it pads by hand, and what it must
/// not do when the system's own insets are the point. It is not a group: what
/// is in it are still elements of their own, at the edges they were put at.
pub fn safeArea(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try boxProps(e, j, &.{}, "class");
    const box = try open(e, j, "ui.div(c).safeArea()");
    try emit_jsx_mod.children(e, j.children, box.bits);
    try shut(e);
}

/// `<Toolbar class="gap-3">…</Toolbar>`: a row of controls across the top of a
/// screen — as wide as what it is in, its items centred, a small gap between
/// them and a small padding of its own.
///
/// It is one stop for a reader: `ui.access.Role` has no toolbar, and a `group`
/// is the role that fits, read as the element its controls are in. (`list`
/// would hold them as rows of a list, which a toolbar's buttons are not.)
pub fn toolbar(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try boxProps(e, j, &.{}, "class");
    const box = try open(e, j, "ui.div(c).row().wFull().itemsCenter().gap(2).px(3).py(2)");
    try e.line("ui.access.describe(c, {s}.index, .{{ .role = .group }});", .{box.name});
    try emit_jsx_mod.children(e, j.children, box.bits);
    try shut(e);
}

/// `<TitleBar title="Tasks">…</TitleBar>`: the top row of a window that draws
/// its own — the title, a spacer, then the app's trailing controls (a menu
/// button, a search field, the buttons it puts beside the window's own).
///
/// The title is 15 points and semibold; a class that names a size or a weight
/// (`text-lg`, `font-medium`) has the last word, since a class comes after. A
/// bar with no `title` draws only its controls, at the trailing edge: an
/// app-drawn title bar whose window says what the screen is already.
pub fn titleBar(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try boxProps(e, j, &title_props, "class and title");
    const title = try controls.words(e, j, "title", "Tasks");
    const head = try std.fmt.allocPrint(e.x.a, "ui.div(c).row().wFull().itemsCenter().gap(2).px(3).py(2).pl({d})", .{window_buttons});
    const bar = try open(e, j, head);
    if (title) |words| {
        // What the title is drawn with: the class's own text, or the bar's.
        var bits = bar.bits;
        bits.size = bits.size orelse 15;
        bits.weight = bits.weight orelse ".semibold";
        try e.line("ui.text(c, tsxStr(c, {s}), {s});", .{ words, try emit_jsx_mod.textOpts(e, bits) });
    }
    try e.line("ui.spacer(c);", .{});
    try emit_jsx_mod.children(e, j.children, bar.bits);
    try shut(e);
}

const split_props = [_][]const u8{ "width", "breakpoint", "min", "max", "height", "draggable", "content" };

/// `<SplitView width={220} content={<Column>…</Column>}>…sidebar…</SplitView>`:
/// a sidebar beside the content while the window is wide enough, and the
/// content alone when it is not. The children are the sidebar; the `content`
/// prop is what stays.
pub fn splitView(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &split_props, "width, breakpoint, min, max, height, draggable and content", "it is not a box: give it a width");
    const content = j.prop("content") orelse
        return e.x.fail(j.line, "a <SplitView> needs content={{<Column>…</Column>}}: what stays", .{});
    if (content.kind != .jsx) return e.x.fail(content.line, "a <SplitView>'s content is an element: content={{<Column>…</Column>}}", .{});
    var fields: std.ArrayList([]const u8) = .empty;
    try controls.numberField(e, j, "width", "width", "240", &fields);
    try controls.numberField(e, j, "breakpoint", "breakpoint", "620", &fields);
    try controls.numberField(e, j, "min", "min", "160", &fields);
    try controls.numberField(e, j, "max", "max", "460", &fields);
    if (j.prop("height")) |v| {
        _ = try controls.numberOf(e, v, "height");
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".height = .{{ .px = {s} }}", .{try emit.expr(e, v)}));
    }
    if (j.prop("draggable")) |v| switch (v.kind) {
        .boolean => |b| if (!b) try fields.append(e.x.a, ".draggable = false"),
        else => return e.x.fail(v.line, "draggable is a flag: draggable={{false}}", .{}),
    };
    const s = try e.tempName("split");
    e.uses_kit = true;
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("var {s} = kit.split.begin(c, {s});", .{ s, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
    // The children are the sidebar: drawn only while both columns show.
    try e.line("if ({s}.wide) {{", .{s});
    e.indent += 1;
    try emit_jsx_mod.children(e, j.children, .{});
    e.indent -= 1;
    try e.line("}}", .{});
    try e.line("kit.split.middle(&{s});", .{s});
    // The content comes after the band, in the column that stays.
    try emit_jsx_mod.children(e, &.{.{ .element = content.kind.jsx }}, .{});
    try e.line("{s}.end();", .{s});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

const nav_props = [_][]const u8{ "title", "depth", "height", "onBack" };

/// `<NavStack title={…} depth={path().length} onBack={() => …}>…page…</NavStack>`:
/// a header with the way back, and the page under it sliding in when a deeper
/// one is pushed. The stack is the app's: `depth` is how many pages deep this
/// one is, and the chevron goes back when there is one behind it.
pub fn navStack(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.unknownProps(e, j, &nav_props, "title, depth, height and onBack", "it wraps the page: say height={300}");
    const title = if (j.prop("title")) |_| try controls.words(e, j, "title", "Inbox") else null;
    const depth = if (j.prop("depth")) |v| blk: {
        // A count, from a signal or written out: either is a number here.
        const ty = emit.typeOf(e, v) orelse return e.x.fail(v.line, "depth is how deep the page is: depth={{{s}}}", .{"1"});
        if (ty != .number) return e.x.fail(v.line, "depth is a number, not a {s}", .{controls.typeName(ty)});
        break :blk try std.fmt.allocPrint(e.x.a, "@as(usize, @intCast({s}))", .{try emit.expr(e, v)});
    } else "1";
    var fields: std.ArrayList([]const u8) = .empty;
    if (title) |t| try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".title = {s}", .{t}));
    try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".depth = {s}", .{depth}));
    if (j.prop("height")) |v| {
        const ty = emit.typeOf(e, v) orelse return e.x.fail(v.line, "height is a number: height={{300}}", .{});
        if (ty != .number) return e.x.fail(v.line, "height is a number, not a {s}", .{controls.typeName(ty)});
        try fields.append(e.x.a, try std.fmt.allocPrint(e.x.a, ".height = .{{ .px = {s} }}", .{try emit.expr(e, v)}));
    }
    const nav = try e.tempName("nav");
    e.uses_kit = true;
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("var {s} = kit.nav_stack.begin(c, {s});", .{ nav, try emit_jsx_mod.structLiteral(e.x.a, fields.items) });
    try emit_jsx_mod.children(e, j.children, .{});
    // The chevron is read before the page closes, and pops the app's stack.
    try e.line("if ({s}.back) {{", .{nav});
    e.indent += 1;
    if (j.prop("onBack")) |h| {
        try emit.handler(e, h);
    } else try e.line("_ = &{s};", .{nav});
    e.indent -= 1;
    try e.line("}}", .{});
    try e.line("{s}.end();", .{nav});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}

/// A dock's panels are `{ title }` each, and a panel without one has no tab.
const panels_wording = pickers.Wording{
    .missing = "a <{s}> needs panels={{[{{ title: \"Editor\" }}]}}: the tabs it draws",
    .not_array = "a <{s}>'s panels are an array of {{ title }}: panels={{[{{ title: \"Editor\" }}]}}",
    .empty = "a <{s}>'s panels are an array of {{ title }}: panels={{[{{ title: \"Editor\" }}]}}",
    .spread = "a <{s}>'s panels are written out: a spread names none",
    .not_item = "a <{s}>'s panels are {{ title: \"Editor\" }}",
};

/// One panel: its title, which is its tab's words.
fn onePanel(e: *emit.Emit, ex: *ast.Expr) diag.Error![]const u8 {
    if (ex.kind != .object) return e.x.fail(ex.line, "a panel is {{ title: \"Editor\" }}", .{});
    for (ex.kind.object.fields) |f| {
        if (!std.mem.eql(u8, f.name, "title")) continue;
        if (f.value.kind != .string) return e.x.fail(f.value.line, "a panel's title is a string: title=\"Editor\"", .{});
        return std.fmt.allocPrint(e.x.a, ".{{ .title = {s} }}", .{try emit.quote(e.x.a, f.value.kind.string)});
    }
    return e.x.fail(ex.line, "a panel needs title=\"Editor\": the tab's words", .{});
}

fn dock_panels(e: *emit.Emit, j: *ast.Jsx) diag.Error![]const u8 {
    return pickers.literal(e, j, "panels", panels_wording, .object, onePanel);
}

const dock_props = [_][]const u8{ "panels", "height", "content" };

/// `<DockArea panels={[{ title: "Editor" }, { title: "Outline" }]} height={300}
/// content={(p) => <Column>…</Column>} />`: a dock of tabs, drawn by
/// `kit.dock_area`. What a panel holds is the `content` arrow, its parameter
/// the panel's place in the list.
pub fn dockArea(e: *emit.Emit, j: *ast.Jsx) diag.Error!void {
    try controls.refused(e, j, &dock_props, "panels, height and content", "say height={300} instead", "a <{s}> is empty: its panels are the panels={{[{{ title: \"Editor\" }}]}} it is given");
    const list = try dock_panels(e, j);
    const content = j.prop("content") orelse
        return e.x.fail(j.line, "a <DockArea> needs content={{(p) => <Column>…</Column>}}: what a panel holds", .{});
    if (content.kind != .arrow) return e.x.fail(content.line, "a <DockArea>'s content is an arrow: content={{(p) => …}}", .{});
    if (content.kind.arrow.params.len != 1) return e.x.fail(content.line, "a <DockArea>'s content takes the panel: content={{(p) => …}}", .{});
    if (e.dock != null) return e.x.fail(j.line, "one <DockArea> to a file: the dock it draws is one", .{});
    // The content is a function of the file, not of a component's props: it
    // is written where they are not in scope, so a prop read there is a name
    // nothing knows. Say that, rather than let it fail as an unknown name.
    if (e.component_props > 0)
        return e.x.fail(content.line, "a <DockArea>'s content is written once for the file, so it reads signals, not a component's props: put the dock on the screen, and pass it what it needs as a panel", .{});
    e.dock = .{ .body = content.kind.arrow.body, .param = content.kind.arrow.params[0] };
    const array = try e.tempName("panels");
    const box = try e.tempName("d");
    e.uses_kit = true;
    try e.line("{{", .{});
    e.indent += 1;
    try e.pushScope();
    try e.line("const {s}: []const kit.dock_area.Panel = &.{{ {s} }};", .{ array, list });
    const head = if (j.prop("height")) |v| blk: {
        _ = try controls.numberOf(e, v, "height");
        break :blk try std.fmt.allocPrint(e.x.a, "ui.div(c).column().h({s})", .{try emit.expr(e, v)});
    } else "ui.div(c).column().h(300)";
    try e.line("const {s} = {s};", .{ box, head });
    try e.line("defer {s}.end();", .{box});
    try e.line("s.dock.view(c, {s}, .{{}}, s, kit.dock_area.Hooks(State, DockApp.content));", .{array});
    e.popScope();
    e.indent -= 1;
    try e.line("}}", .{});
}
