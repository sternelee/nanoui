//! Code generation: the TSX view as a Zig function of its state. A signal
//! becomes a `State` field, an element a `ui.div(c)` chain or a widget, and a
//! component a function taking `*State` and `*ui.Context`. Expressions carry
//! a type where one is known (`typeOf`), and a list or a record literal takes
//! the type of its context (`exprAs`).
const std = @import("std");
const ast = @import("ast.zig");
const style = @import("style.zig");
const diag = @import("diag.zig");
const types_mod = @import("types.zig");
const jsx_emit = @import("emit_jsx.zig");
const list_emit = @import("emit_list.zig");
const state_emit = @import("emit_state.zig");
const signals_mod = @import("emit_signals.zig");
const props_mod = @import("emit_props.zig");
const stmt_mod = @import("emit_stmt.zig");
pub const stmt = stmt_mod.stmt;
pub const signalWrite = stmt_mod.signalWrite;
pub const signalRead = stmt_mod.signalRead;
pub const localDecl = stmt_mod.localDecl;
const expr_mod = @import("emit_expr.zig");
pub const typeOf = expr_mod.typeOf;
pub const exprAs = expr_mod.exprAs;
pub const expr = expr_mod.expr;
pub const caseTag = expr_mod.caseTag;
pub const isProp = expr_mod.isProp;
pub const capture = expr_mod.capture;
pub const cond = expr_mod.cond;
pub const writeCallbacks = props_mod.writeCallbacks;
pub const component = props_mod.component;
pub const propsStruct = props_mod.propsStruct;
pub const localFunction = props_mod.localFunction;
pub const capturesOf = props_mod.capturesOf;
pub const capturesOfWith = props_mod.capturesOfWith;
pub const handler = props_mod.handler;
pub const handlerWith = props_mod.handlerWith;
pub const handlerBody = props_mod.handlerBody;
pub const newCallback = props_mod.newCallback;
pub const newCallbackWith = props_mod.newCallbackWith;
pub const newChildrenCallback = props_mod.newChildrenCallback;
pub const newExpr = props_mod.newExpr;
pub const collectSignals = signals_mod.collectSignals;
pub const findTextFields = signals_mod.findTextFields;
pub const signalCall = signals_mod.signalCall;
pub const numberLiteral = signals_mod.numberLiteral;
pub const isLiteral = signals_mod.isLiteral;
const text_emit = @import("emit_text.zig");
const image_emit = @import("emit_image.zig");
const mem_mod = @import("emit_mem.zig");
const toast_emit = @import("emit_toast.zig");
const date_emit = @import("emit_date.zig");

const spaces: [240]u8 = @splat(' ');
pub const title = text_emit.title;
pub const quote = text_emit.quote;
/// Where the .tsx is, for the pictures it names: what a `src` is read from,
/// and how the .tsx's directory is written from the output file's.
pub const Where = image_emit.Where;
pub const Asset = image_emit.Asset;

pub fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

pub const Signal = struct {
    name: []const u8,
    ty: ast.Type,
    zig_type: []const u8,
    /// A scalar signal's first value as Zig writes it; a signal that owns
    /// memory starts empty, and `init` sets its first value from `first`.
    init: []const u8 = "",
    first: ?*ast.Expr = null,
    owned: bool,
    /// Its setter (`setTasks`), for a signal that owns memory.
    setter: []const u8 = "",
    /// A string signal a `TextField` edits: the field is a `ui.TextBuffer`,
    /// which keeps its own memory; `name()` reads its text, `set` replaces it.
    text_buffer: bool = false,
};

/// A name in scope: what it reads as, and its type when known.
pub const Binding = struct { text: []const u8, ty: ?ast.Type = null };

/// A component-local piece of state: `useState(...)`, kept in the context.
pub const LocalState = struct { ty: ast.Type, zig_type: []const u8 };

/// How many of each element that keeps its state under an id are written:
/// one counter each (`Emit.ids`).
pub const Ids = struct {
    collapsible: usize = 0,
    accordion: usize = 0,
    dialog: usize = 0,
    sheet: usize = 0,
    menu: usize = 0,
    popover: usize = 0,
};

/// `onToggle={() => …}` given to a component: a function the component calls.
pub const Callback = struct {
    /// The Zig name of the function written for it.
    name: []const u8,
    /// An arrow (`() => …`), or a block (`function add() { … }`).
    handler: ?*ast.Expr = null,
    body: ?*ast.Stmt = null,
    site: []const u8,
    /// A component's children, rendered where it calls `children()`.
    children: ?[]const ast.JsxChild = null,
    inherited: style.TextBits = .{},
    /// The locals of the call site the body reads, copied into the
    /// callback's context: `{ name, text, ty }`.
    captures: std.ArrayList(Binding) = .empty,
    /// The context struct's name (`Cb3`), when it has captures.
    ctx_name: []const u8 = "",
    /// The value the component calls it with, when it takes one, and the
    /// name the arrow gives it.
    arg_ty: ?ast.Type = null,
    param_name: []const u8 = "",
};

/// A component's callback prop, as Zig declares it: a function taking the
/// state and the context its call site gave it.
pub const callback_ty = "Callback";

/// A `.tsx` this one imports: its components are compiled into a unit of
/// their own, and called qualified here.
/// What a `<DockArea>` holds: the arrow that draws a panel, and its parameter.
pub const Dock = struct {
    body: *ast.Stmt,
    param: []const u8,
};

pub const Part = struct {
    /// The name it is called by: the file's, without its extension.
    alias: []const u8,
    /// The names the import lists.
    names: []const []const u8,
    program: *ast.Program,
    line: u32 = 0,
};

pub const Emit = struct {
    x: *diag.Ctx,
    out: std.ArrayList(u8) = .empty,
    indent: usize = 0,
    signals: std.ArrayList(Signal) = .empty,
    components: []const []const u8 = &.{},
    imports: [][]const u8 = &.{},
    local_state: std.StringHashMapUnmanaged(LocalState) = .empty,
    /// The components' props, by name, and the callbacks a component is
    /// given at a call site (`onToggle={…}`), written as functions.
    props: std.StringHashMapUnmanaged([]const ast.Prop) = .{},
    callbacks: std.ArrayList(Callback) = .empty,
    /// The argument types of the callbacks components are given.
    callback_args: std.ArrayList(ast.Type) = .empty,
    types: types_mod.Types,
    mem: mem_mod.Mem = undefined,
    scopes: std.ArrayList(std.StringHashMapUnmanaged(Binding)) = .empty,
    /// The string signals a `TextField` edits (`value={name()}`).
    text_bound: std.StringHashMapUnmanaged(void) = .empty,
    temp: usize = 0,
    block: usize = 0,
    source: []const u8,
    /// Where a list is built: the frame's memory in a view, the state's own
    /// in `init`, where a literal is written as it is (`static_ctx`).
    alloc: []const u8 = "c.alloc()",
    static_ctx: bool = false,
    /// While finding what a callback reads from its call site: the names it
    /// looked up and did not find, in order, with their bindings.
    probing: bool = false,
    probe_found: std.ArrayList(Binding) = .empty,
    /// The scopes a callback is written from, while probing what it captures.
    caller_scopes: []const std.StringHashMapUnmanaged(Binding) = &.{},
    /// The pictures the view embeds (`@embedFile`), each the first time its
    /// The pictures the view embeds (`@embedFile`), each the first time its
    /// `src` is written, and where in `out` their consts go.
    assets: image_emit.Table = .{},
    assets_at: usize = 0,
    /// Whether a picker is used, and so whether the preamble names `kit`;
    /// where in `out` that line goes.
    uses_kit: bool = false,
    kit_at: usize = 0,
    /// A unit of components another file calls: they are generic over the
    /// state's type, and it has no `State` or `view` of its own.
    generic: bool = false,
    /// How the state's type is written: `State`, or `S` in a generic unit.
    st: []const u8 = "State",
    /// The `<Canvas>` a shape is being drawn into, while its children are
    /// written: the name of the canvas local, so a shape knows where to draw.
    canvas: ?[]const u8 = null,
    /// The components another file holds, by the module they are called
    /// through (`board.TaskRow`).
    external: std.StringHashMapUnmanaged([]const u8) = .{},
    /// Whether the view can use the toaster — a `<Toaster>` in it, or a
    /// `toast(…)` — and so whether `State` keeps one.
    toasts: bool = false,
    /// The dock a `<DockArea>` draws: its panels and what a panel holds. The
    /// app struct that draws them is written after the components, which is
    /// where Zig allows a file-scope name to be used before it is declared.
    dock: ?Dock = null,
    /// Whether the file draws a `<DockArea>`, read from the tree before the
    /// state is written: the dock field is in `State`, and is made there.
    dock_used: bool = false,
    /// How many props the component being written takes: what a `<DockArea>`'s
    /// content cannot read, because it is written once for the file.
    component_props: usize = 0,
    /// How many `Select`s are written, for the id each keeps its open list
    /// under: `kit.select`'s state is per parent, so two in one row differ.
    selects: usize = 0,
    /// How many of each element that keeps its state under an id are
    /// written: `tsx_dialog_0`, `tsx_dialog_1` — two on one screen must not
    /// share the motion and the open list of one.
    ids: Ids = .{},
    /// Whether a date element is written — a `Calendar`, a `DatePicker`, a
    /// `TimeField` — and so whether the preamble carries the date maths. A
    /// file without one generates the Zig it did before there was any.
    uses_date: bool = false,

    pub fn line(e: *Emit, comptime fmt: []const u8, args: anytype) diag.Error!void {
        if (fmt.len > 0) try e.out.appendSlice(e.x.a, spaces[0..@min(spaces.len, e.indent * 4)]);
        try e.out.print(e.x.a, fmt, args);
        try e.out.append(e.x.a, '\n');
    }

    /// Whether any signal owns memory, and so whether `State` has a sweep.
    pub fn hasOwned(e: *Emit) bool {
        for (e.signals.items) |s| if (s.owned) return true;
        return false;
    }

    /// The id the next `what` keeps its state under, as the Zig string a
    /// call is given: `"tsx_dialog_0"`, then `"tsx_dialog_1"`.
    pub fn nextId(e: *Emit, comptime what: []const u8) diag.Error![]const u8 {
        const n = @field(e.ids, what);
        @field(e.ids, what) = n + 1;
        return std.fmt.allocPrint(e.x.a, "\"tsx_" ++ what ++ "_{d}\"", .{n});
    }

    /// Whether any component takes a callback, and so whether `Callback` is
    /// declared.
    pub fn hasCallbacks(e: *Emit) bool {
        var it = e.props.valueIterator();
        while (it.next()) |ps| for (ps.*) |p| if (p.ty == null or p.ty.? == .callback) return true;
        return e.callbacks.items.len > 0;
    }

    /// A line break inside an expression, at the indentation `extra` levels
    /// from the current one (a nested block's closing line is one less).
    pub fn nl(e: *Emit, extra: i32) diag.Error![]const u8 {
        const level: i32 = @as(i32, @intCast(e.indent)) + extra;
        const n: usize = @intCast(@max(0, level) * 4);
        return try std.fmt.allocPrint(e.x.a, "\n{s}", .{spaces[0..@min(spaces.len, n)]});
    }

    /// Inside a block expression: the lines after its first are one level
    /// in, and the block has a label no block around it uses.
    pub fn enterBlock(e: *Emit) diag.Error![]const u8 {
        e.indent += 1;
        e.block += 1;
        return if (e.block == 1) "blk" else try std.fmt.allocPrint(e.x.a, "blk{d}", .{e.block});
    }

    pub fn leaveBlock(e: *Emit) void {
        e.indent -= 1;
        e.block -= 1;
    }

    pub fn tempName(e: *Emit, comptime prefix: []const u8) diag.Error![]const u8 {
        e.temp += 1;
        return std.fmt.allocPrint(e.x.a, prefix ++ "{d}", .{e.temp});
    }

    pub fn pushScope(e: *Emit) diag.Error!void {
        try e.scopes.append(e.x.a, .{});
    }

    pub fn popScope(e: *Emit) void {
        if (e.scopes.items.len == 0) return;
        var scope = e.scopes.pop().?;
        scope.deinit(e.x.a);
    }

    pub fn declare(e: *Emit, name: []const u8, text: []const u8, ty: ?ast.Type) diag.Error!void {
        if (e.scopes.items.len == 0) return;
        try e.scopes.items[e.scopes.items.len - 1].put(e.x.a, name, .{ .text = text, .ty = ty });
    }

    pub fn lookup(e: *Emit, name: []const u8) ?Binding {
        var i = e.scopes.items.len;
        while (i > 0) {
            i -= 1;
            if (e.scopes.items[i].get(name)) |b| return b;
        }
        return null;
    }

    pub fn signal(e: *Emit, name: []const u8) ?*Signal {
        for (e.signals.items) |*s| if (eq(s.name, name)) return s;
        return null;
    }

    pub fn isSignal(e: *Emit, name: []const u8) bool {
        return e.signal(name) != null;
    }

    pub fn isComponent(e: *Emit, name: []const u8) bool {
        for (e.components) |c| if (eq(c, name)) return true;
        return e.external.get(name) != null;
    }

    /// The module a component from another file is called through.
    pub fn moduleOf(e: *Emit, name: []const u8) ?[]const u8 {
        return e.external.get(name);
    }
};

pub fn generate(x: *diag.Ctx, prog: *ast.Program, source: []const u8, where: image_emit.Where, parts: []const Part) diag.Error![]const u8 {
    var e: Emit = .{ .x = x, .source = source, .assets = .{ .where = where }, .types = .{ .x = x, .interfaces = prog.interfaces, .unions = prog.unions } };
    e.generic = where.parts;
    e.st = if (where.parts) "S" else "State";
    e.mem = .{ .x = x, .types = &e.types };
    // A record built here for a part's prop is typed by the part's own
    // interface, so its fields are known here too — read, never written: the
    // names stay in the file that declares them.
    if (parts.len > 0) {
        var ifaces: std.ArrayList(ast.Interface) = .empty;
        var unions: std.ArrayList(ast.Union) = .empty;
        try ifaces.appendSlice(x.a, prog.interfaces);
        try unions.appendSlice(x.a, prog.unions);
        for (parts) |part| {
            try ifaces.appendSlice(x.a, part.program.interfaces);
            try unions.appendSlice(x.a, part.program.unions);
        }
        e.types.interfaces = ifaces.items;
        e.types.unions = unions.items;
    }
    var names: std.ArrayList([]const u8) = .empty;
    for (prog.components) |c| {
        try names.append(x.a, c.name);
        try e.props.put(x.a, c.name, c.props);
    }
    e.components = names.items;
    var import_names: std.ArrayList([]const u8) = .empty;
    for (prog.imports) |imp| {
        if (imp.alias) |a| try import_names.append(x.a, a);
        for (imp.names) |n| try import_names.append(x.a, n);
    }
    e.imports = import_names.items;
    // The components another file holds: their props are read from it, so a
    // call site here builds the same struct its own file would.
    for (parts) |part| {
        for (part.program.components) |c| {
            if (e.isComponent(c.name)) return x.fail(part.line, "'{s}' is declared here and imported from ./{s}", .{ c.name, part.alias });
            try e.props.put(x.a, c.name, c.props);
            try e.external.put(x.a, c.name, part.alias);
        }
    }
    for (prog.components) |c| try findTextFields(&e, c.body);
    for (prog.components) |c| try collectSignals(&e, c.body);
    // A part has no state of its own: a signal is the view's, handed down as
    // a prop like any other value.
    if (e.generic and e.signals.items.len > 0) {
        return x.fail(prog.components[0].line, "a signal is declared by the view, not by a part: pass it in as a prop", .{});
    }
    // The toaster's field in `State` is written before the view is, so
    // whether the file uses one is read from the tree first.
    try toast_emit.scan(&e, prog);
    // The date maths goes into the preamble, which is written before the
    // elements are, so whether the file holds a date element is read from
    // the tree first too.
    try date_emit.scan(&e, prog);

    try e.line("//! Generated by `nui tsx` from {s}: edit the TSX, not this file.", .{source});
    try e.line("const std = @import(\"std\");", .{});
    try e.line("const nanoui = @import(\"nanoui\");", .{});
    try e.line("const ui = nanoui.ui;", .{});
    try e.line("const motion = ui.motion;", .{});
    // A picker calls `kit`, whose line is written here once one is used.
    e.kit_at = e.out.items.len;
    for (prog.imports) |imp| {
        if (std.mem.eql(u8, imp.path, "nanoui")) {
            if (imp.alias) |a| try e.line("const {s} = nanoui;", .{a});
            for (imp.names) |n| {
                if (std.mem.eql(u8, n, "motion")) {} else try e.line("const {s} = nanoui.{s};", .{ n, n });
            }
        } else if (partOf(parts, imp.path)) |part| {
            // Another .tsx: its components are called through the module, and
            // the other names it exports (its types) are aliased.
            try e.line("const {s} = @import(\"{s}.zig\").parts({s});", .{ part.alias, part.alias, e.st });
            for (imp.names) |n| {
                if (e.external.get(n) != null) continue;
                // A name that is not a component is the part's type: aliased
                // here, and `pub` so a test can name it too.
                try e.line("pub const {s} = {s}.{s};", .{ n, part.alias, n });
            }
        } else {
            if (imp.alias) |a| try e.line("const {s} = @import(\"{s}\");", .{ a, imp.path });
            for (imp.names) |n| try e.line("const {s} = @import(\"{s}\").{s};", .{ n, imp.path, n });
            if (imp.names.len == 0 and imp.alias == null) try e.line("const _ = @import(\"{s}\");", .{imp.path});
        }
    }
    if (prog.imports.len > 0) try e.line("", .{});
    try e.line("", .{});
    // A picture's bytes are known only once the elements are written, so its
    // consts are put here: after the imports, before the unions.
    // A part is one generic container: everything below is written inside
    // `parts(comptime S: type)`, so its components, props and callbacks name
    // the caller's state as `S` without each of them being generic.
    if (e.generic) {
        try e.line("pub fn parts(comptime S: type) type {{", .{});
        try e.line("    return struct {{", .{});
        e.indent += 2;
    }
    e.assets_at = e.out.items.len;
    try state_emit.unions(&e, prog.unions);
    try state_emit.interfaces(&e, prog.interfaces);
    if (!e.generic) {
        try state_emit.state(&e);
        try e.mem.write(&e);
    }
    try helpers(&e);

    for (prog.components) |c| try propsStruct(&e, c);
    for (prog.components) |c| try component(&e, c);
    try callbackStructs(&e);
    // What a dock's panels hold: the arrow, as a function of the panel.
    if (e.dock) |d| {
        try e.line("/// What a <DockArea>'s panels hold, as its content arrow draws it.", .{});
        try e.line("const DockApp = struct {{", .{});
        try e.line("    pub fn content(s: *State, c: *ui.Context, panel: kit.dock_area.PanelId) void {{", .{});
        e.indent += 2;
        try e.line("_ = &s;", .{});
        try e.line("_ = &c;", .{});
        try e.pushScope();
        try e.declare(d.param, "panel", .number);
        const rows_emit = @import("emit_rows.zig");
        try rows_emit.drawRow(&e, d.body);
        e.popScope();
        e.indent -= 2;
        try e.line("    }}", .{});
        try e.line("}};", .{});
        try e.line("", .{});
    }
    try writeCallbacks(&e);

    if (!e.generic) {
        const root = rootOf(prog);
        try e.line("/// The app's view: `ui.View.init(&state, view)`.", .{});
        try e.line("pub fn view(s: *State, c: *ui.Context) void {{", .{});
        e.indent += 1;
        if (e.hasOwned()) try e.line("s.sweep();", .{});
        if (e.props.get(root)) |ps| if (ps.len > 0) return x.fail(prog.components[0].line, "'{s}' is the root: it takes no props", .{root});
        try e.line("{s}(s, c);", .{root});
        e.indent -= 1;
        try e.line("}}", .{});
    }
    if (e.generic) {
        e.indent -= 2;
        try e.line("    }};", .{});
        try e.line("}}", .{});
    }
    const asset_consts = try e.assets.consts(&e);
    if (asset_consts.len > 0) try e.out.insertSlice(x.a, e.assets_at, asset_consts);
    if (e.uses_kit) try e.out.insertSlice(x.a, e.kit_at, "const kit = nanoui.kit;\n");
    return e.out.items;
}

fn rootOf(prog: *ast.Program) []const u8 {
    for (prog.components) |c| if (eq(c.name, "App")) return c.name;
    return prog.components[prog.components.len - 1].name;
}

/// The part a `./x` import names, by its path.
fn partOf(parts: []const Part, path: []const u8) ?Part {
    for (parts) |p| {
        const rel = if (std.mem.startsWith(u8, path, "./")) path[2..] else path;
        if (std.mem.eql(u8, std.fs.path.basename(rel), p.alias)) return p;
    }
    return null;
}

/// The callbacks given to components, each a function of the state. They are
/// written after the components, so a handler's body can call any of them.
/// A callback's signature: the context its call site gave it, and the state.
fn helpers(e: *Emit) diag.Error!void {
    if (e.hasCallbacks()) {
        // A component's callback: its call site's context, and the function.
        try e.line("/// A callback a component is given: what its call site captured, and", .{});
        try e.line("/// the function, which takes it and the state.", .{});
        try e.line("const Callback = struct {{", .{});
        try e.line("    ctx: ?*const anyopaque = null,", .{});
        try e.line("    f: ?*const fn (ctx: ?*const anyopaque, s: *{s}, c: *ui.Context) void = null,", .{e.st});
        try e.line("", .{});
        try e.line("    pub fn call(self: Callback, s: *{s}, c: *ui.Context) void {{", .{e.st});
        try e.line("        if (self.f) |f| f(self.ctx, s, c);", .{});
        try e.line("    }}", .{});
        try e.line("}};", .{});
        try e.line("", .{});
    }
    try e.line("/// A string for a widget: a string is itself, anything else is its text.", .{});
    try e.line("fn tsxStr(c: *ui.Context, v: anytype) []const u8 {{", .{});
    try e.line("    return switch (@typeInfo(@TypeOf(v))) {{", .{});
    try e.line("        .pointer => v,", .{});
    try e.line("        .@\"enum\" => @tagName(v),", .{});
    try e.line("        else => std.fmt.allocPrint(c.alloc(), \"{{}}\", .{{v}}) catch \"\",", .{});
    try e.line("    }};", .{});
    try e.line("}}", .{});
    try e.line("", .{});
    try e.line("/// A union's value by its name: the option a list holds, as its type.", .{});
    try e.line("fn tsxTag(comptime T: type, v: []const u8) T {{", .{});
    try e.line("    const names = @typeInfo(T).@\"enum\".field_names;", .{});
    try e.line("    inline for (names) |name| {{", .{});
    try e.line("        if (std.mem.eql(u8, name, v)) return @field(T, name);", .{});
    try e.line("    }}", .{});
    try e.line("    return @field(T, names[0]);", .{});
    try e.line("}}", .{});
    try e.line("", .{});
    try e.line("/// A string in upper or lower case, held by the frame's memory.", .{});
    try e.line("fn tsxUpper(c: *ui.Context, v: []const u8) []const u8 {{", .{});
    try e.line("    const out = c.alloc().alloc(u8, v.len) catch return v;", .{});
    try e.line("    for (v, out) |ch, *o| o.* = std.ascii.toUpper(ch);", .{});
    try e.line("    return out;", .{});
    try e.line("}}", .{});
    try e.line("fn tsxLower(c: *ui.Context, v: []const u8) []const u8 {{", .{});
    try e.line("    const out = c.alloc().alloc(u8, v.len) catch return v;", .{});
    try e.line("    for (v, out) |ch, *o| o.* = std.ascii.toLower(ch);", .{});
    try e.line("    return out;", .{});
    try e.line("}}", .{});
    try e.line("/// A string's `slice`: from `from`, to `to` (a negative `to` is its end).", .{});
    try e.line("fn tsxSlice(v: []const u8, from: i32, to: i32) []const u8 {{", .{});
    try e.line("    const n = v.len;", .{});
    try e.line("    const a: usize = @min(@as(usize, @intCast(@max(from, 0))), n);", .{});
    try e.line("    const b: usize = if (to < 0) n else @min(@as(usize, @intCast(to)), n);", .{});
    try e.line("    return v[a..@max(a, b)];", .{});
    try e.line("}}", .{});
    try e.line("/// A string's `indexOf`: the offset, or -1 when it is not there.", .{});
    try e.line("fn tsxIndexOf(v: []const u8, needle: []const u8) i32 {{", .{});
    try e.line("    const at = std.mem.indexOf(u8, v, needle) orelse return -1;", .{});
    try e.line("    return @intCast(at);", .{});
    try e.line("}}", .{});
    try e.line("", .{});
    try e.line("/// A string built from parts, held by the frame's memory.", .{});
    try e.line("fn tsxFmt(c: *ui.Context, comptime fmt: []const u8, args: anytype) []const u8 {{", .{});
    try e.line("    return std.fmt.allocPrint(c.alloc(), fmt, args) catch \"\";", .{});
    try e.line("}}", .{});
    try e.line("", .{});
    // A date element reads a day or a time out of the string its signal
    // holds: the framework has no date type of its own, so these are the
    // parsing and the calendar arithmetic that string needs.
    if (e.uses_date) try date_emit.helpers(e);
}

/// The date maths a `<Calendar>` and its siblings need: a day and a time
/// are strings the signal holds, so a month's grid is arithmetic over them.
/// Written only when a date element is in the view.
/// A callback a component calls with a value: one struct per value type,
/// written once the call sites have named them.
fn callbackStructs(e: *Emit) diag.Error!void {
    for (e.callback_args.items) |ty| {
        const arg = try e.types.zig(ty, 0);
        const name = try std.fmt.allocPrint(e.x.a, "Callback{s}", .{try types_mod.Types.suffix(e.x.a, ty)});
        try e.line("/// A callback a component is given, called with a {s}.", .{arg});
        try e.line("const {s} = struct {{", .{name});
        try e.line("    ctx: ?*const anyopaque = null,", .{});
        try e.line("    f: ?*const fn (ctx: ?*const anyopaque, s: *{s}, c: *ui.Context, arg: {s}) void = null,", .{ e.st, arg });
        try e.line("", .{});
        try e.line("    pub fn call(self: {s}, s: *{s}, c: *ui.Context, arg: {s}) void {{", .{ name, e.st, arg });
        try e.line("        if (self.f) |f| f(self.ctx, s, c, arg);", .{});
        try e.line("    }}", .{});
        try e.line("}};", .{});
        try e.line("", .{});
    }
}
