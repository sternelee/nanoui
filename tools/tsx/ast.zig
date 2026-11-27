//! The TSX subset's syntax tree: elements, components, statements and
//! expressions, as the compiler reads them, and the types a view names.
const std = @import("std");

/// A TS type the compiler knows: `number`, `string`, `boolean`, an
/// `interface`'s name, or an array of one of them (`Task[]`).
pub const Type = union(enum) {
    number,
    string,
    boolean,
    name: []const u8,
    array: *Type,
    /// `() => void`: a component's callback prop.
    callback,
    /// `(task: Task) => void`: a callback prop the component calls with a value.
    callback_of: *Type,
    /// A component's children, rendered where it says `children()`.
    children,

    /// `number` as Zig writes it when nothing else says: a whole number.
    pub fn elem(t: Type) ?Type {
        return switch (t) {
            .array => |el| el.*,
            else => null,
        };
    }

    pub fn eql(a: Type, b: Type) bool {
        return switch (a) {
            .number => b == .number,
            .string => b == .string,
            .boolean => b == .boolean,
            .name => |n| switch (b) {
                .name => |m| std.mem.eql(u8, n, m),
                else => false,
            },
            .array => |el| switch (b) {
                .array => |other| el.eql(other.*),
                else => false,
            },
            .callback => b == .callback,
            .callback_of => |t| switch (b) {
                .callback_of => |o| t.eql(o.*),
                else => false,
            },
            .children => b == .children,
        };
    }
};

pub const Field = struct { name: []const u8, ty: Type, optional: bool = false, line: u32 = 0 };

/// `type Status = "open" | "done"`: a value out of a fixed set, a Zig enum.
pub const Union = struct { name: []const u8, values: [][]const u8 = &.{}, line: u32 = 0 };

/// `interface Task { id: number; … }`, or `type Task = { … }`.
pub const Interface = struct { name: []const u8, fields: []Field = &.{}, line: u32 = 0 };

pub const Op = enum { neg, not, pos };

pub const Bin = enum { add, sub, mul, div, mod, eq, ne, lt, le, gt, ge, and_, or_ };

pub const JsxProp = struct {
    name: []const u8,
    /// `onPress={f}`: an expression. `class="row"`: a string. `disabled`: null
    /// is `true`, as HTML's shorthand.
    value: ?*Expr = null,
    line: u32 = 0,
};

pub const JsxChild = union(enum) {
    text: []const u8,
    expr: *Expr,
    element: *Jsx,
};

pub const Jsx = struct {
    name: []const u8,
    props: []JsxProp = &.{},
    children: []JsxChild = &.{},
    line: u32 = 0,

    /// The prop's value: null for shorthand (`disabled`), and null when the
    /// prop is absent too — `has` tells them apart.
    pub fn prop(j: *const Jsx, name: []const u8) ?*Expr {
        for (j.props) |p| if (std.mem.eql(u8, p.name, name)) return p.value;
        return null;
    }

    pub fn has(j: *const Jsx, name: []const u8) bool {
        for (j.props) |p| if (std.mem.eql(u8, p.name, name)) return true;
        return false;
    }
};

/// A template literal's parts, `text${x}text` in order.
pub const Part = union(enum) {
    text: []const u8,
    expr: *Expr,
};

pub const Arrow = struct {
    params: []const []const u8,
    /// A block body, or a `.return_` of the expression the arrow returns.
    body: *Stmt,
};

/// `{ id: 1, title: "x" }`, with an optional leading `{ ...other, done: true }`.
pub const ObjectField = struct { name: []const u8, value: *Expr, line: u32 = 0 };
pub const ObjectLit = struct { spread: ?*Expr = null, fields: []ObjectField = &.{} };

/// An array literal's item: a value, or `...spread`.
pub const ArrayItem = union(enum) { expr: *Expr, spread: *Expr };

pub const Expr = struct {
    kind: Kind,
    line: u32 = 0,

    pub const Kind = union(enum) {
        number: f64,
        null: void,
        /// Written with a decimal point (`0.0`, `1.5`): a float's first value.
        decimal: f64,
        string: []const u8,
        boolean: bool,
        ident: []const u8,
        template: []Part,
        member: struct { obj: *Expr, name: []const u8 },
        index: struct { obj: *Expr, idx: *Expr },
        call: struct { callee: *Expr, args: []*Expr, type_args: []Type = &.{} },
        unary: struct { op: Op, val: *Expr },
        binary: struct { op: Bin, l: *Expr, r: *Expr },
        ternary: struct { cond: *Expr, t: *Expr, f: *Expr },
        /// `i = i + 1`: a local written in place.
        assign: struct { target: *Expr, value: *Expr },
        arrow: Arrow,
        array: []ArrayItem,
        object: ObjectLit,
        jsx: *Jsx,
    };
};

pub const Decl = struct { name: []const u8, ty: ?Type = null, value: ?*Expr = null };

pub const SwitchCase = struct { value: ?*Expr = null, body: *Stmt, line: u32 = 0 };

pub const Stmt = struct {
    kind: Kind,
    line: u32 = 0,

    pub const Kind = union(enum) {
        block: []*Stmt,
        const_: Decl,
        let_: Decl,
        /// `function add() { … }`: a handler the view shares.
        fn_: struct { name: []const u8, body: *Stmt },
        expr: *Expr,
        if_: struct { cond: *Expr, then: *Stmt, els: ?*Stmt },
        for_of: struct { item: []const u8, index: ?[]const u8, iter: *Expr, body: *Stmt },
        while_: struct { cond: *Expr, body: *Stmt },
        switch_: struct { expr: *Expr, cases: []SwitchCase },
        return_: ?*Expr,
        empty,
    };
};

/// A component's prop, from its destructured parameter's type:
/// `({ task, onToggle }: { task: Task; onToggle: () => void })`.
pub const Prop = struct {
    name: []const u8,
    /// A value's type; null for a callback (`() => void`).
    ty: ?Type = null,
    line: u32 = 0,
};

pub const Component = struct {
    name: []const u8,
    /// The arrow's body: a block whose flow ends in a `return` of JSX.
    body: *Stmt,
    params: []const []const u8 = &.{},
    props: []Prop = &.{},
    line: u32 = 0,
};

pub const Import = struct {
    /// Named imports (`{ a, b }`); empty for a default/namespace import.
    names: [][]const u8 = &.{},
    /// The binding name for a default or namespace import.
    alias: ?[]const u8 = null,
    path: []const u8,
    line: u32 = 0,
};

pub const Program = struct {
    imports: []Import = &.{},
    unions: []Union = &.{},
    interfaces: []Interface = &.{},
    components: []Component = &.{},
};
