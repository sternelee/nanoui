//! The parser: a program is components, a component is an arrow whose body
//! ends in JSX, and statements are the small set a view needs — `const`,
//! `if`, `for … of`, `return` and expressions.
const std = @import("std");
const ast = @import("ast.zig");
const diag = @import("diag.zig");
const token = @import("token.zig");
const expressions = @import("parse_expr.zig");

pub const Parser = struct {
    x: *diag.Ctx,
    lex: token.Lexer,
    tok: token.Token = undefined,

    pub const Saved = struct { lex: token.Lexer.State, tok: token.Token };

    pub fn init(x: *diag.Ctx, src: []const u8) diag.Error!Parser {
        var p: Parser = .{ .x = x, .lex = token.Lexer.init(x, src) };
        p.tok = try p.lex.next();
        return p;
    }

    pub fn save(p: *const Parser) Saved {
        return .{ .lex = p.lex.save(), .tok = p.tok };
    }

    pub fn restore(p: *Parser, s: Saved) void {
        p.lex.restore(s.lex);
        p.tok = s.tok;
    }

    pub fn advance(p: *Parser) diag.Error!void {
        p.tok = try p.lex.next();
    }

    pub fn at(p: *const Parser, text: []const u8) bool {
        return (p.tok.kind == .punct or p.tok.kind == .ident) and std.mem.eql(u8, p.tok.text, text);
    }

    pub fn eat(p: *Parser, text: []const u8) diag.Error!bool {
        if (!p.at(text)) return false;
        try p.advance();
        return true;
    }

    pub fn expect(p: *Parser, text: []const u8) diag.Error!void {
        if (!p.at(text)) return p.x.fail(p.tok.line, "expected '{s}', not '{s}'", .{ text, p.tok.text });
        try p.advance();
    }

    pub fn newExpr(p: *Parser, kind: ast.Expr.Kind, line: u32) diag.Error!*ast.Expr {
        const e = try p.x.a.create(ast.Expr);
        e.* = .{ .kind = kind, .line = line };
        return e;
    }

    pub fn newStmt(p: *Parser, kind: ast.Stmt.Kind, line: u32) diag.Error!*ast.Stmt {
        const s = try p.x.a.create(ast.Stmt);
        s.* = .{ .kind = kind, .line = line };
        return s;
    }

    /// The names of a parameter list, `(a: T, b)`, with its parens consumed.
    /// Types are read and dropped: a view's state is its signals.
    pub fn params(p: *Parser) diag.Error![]const []const u8 {
        try p.expect("(");
        var names: std.ArrayList([]const u8) = .empty;
        while (!p.at(")")) {
            if (p.tok.kind == .punct and (std.mem.eql(u8, p.tok.text, "{") or std.mem.eql(u8, p.tok.text, "[")))
                return p.x.fail(p.tok.line, "a parameter here is one name, not a destructuring pattern", .{});
            if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected a parameter name, not '{s}'", .{p.tok.text});
            const name = p.tok.text;
            try p.advance();
            if (p.at(":")) {
                try p.advance();
                try skipType(p);
            }
            try names.append(p.x.a, name);
            if (!try p.eat(",")) break;
        }
        try p.expect(")");
        return names.items;
    }
};

/// A type annotation's tokens, up to what ends it: `=`, `,`, `;`, `=>`, or the
/// closing bracket of the list it is in.
pub fn skipType(p: *Parser) diag.Error!void {
    var depth: usize = 0;
    while (p.tok.kind != .eof) {
        if (p.tok.kind == .punct) {
            const t = p.tok.text;
            if (std.mem.eql(u8, t, "(") or std.mem.eql(u8, t, "[") or std.mem.eql(u8, t, "{") or std.mem.eql(u8, t, "<")) {
                depth += 1;
            } else if (std.mem.eql(u8, t, ")") or std.mem.eql(u8, t, "]") or std.mem.eql(u8, t, "}") or std.mem.eql(u8, t, ">")) {
                if (depth == 0) return;
                depth -= 1;
            } else if (depth == 0 and (std.mem.eql(u8, t, "=") or std.mem.eql(u8, t, ",") or std.mem.eql(u8, t, ";") or std.mem.eql(u8, t, "=>"))) {
                return;
            }
        }
        try p.advance();
    }
}

pub fn program(p: *Parser) diag.Error!*ast.Program {
    var imports: std.ArrayList(ast.Import) = .empty;
    var unions: std.ArrayList(ast.Union) = .empty;
    var components: std.ArrayList(ast.Component) = .empty;
    var interfaces: std.ArrayList(ast.Interface) = .empty;
    while (p.tok.kind != .eof) {
        if (p.tok.kind == .punct and std.mem.eql(u8, p.tok.text, ";")) {
            try p.advance();
        } else if (p.at("import")) {
            try imports.append(p.x.a, try importDecl(p));
        } else if (p.at("export")) {
            try p.advance();
        } else if (p.at("interface")) {
            try interfaces.append(p.x.a, try interface(p));
        } else if (p.at("type")) {
            const kind = try typeDecl(p, &interfaces, &unions);
            _ = kind;
        } else if (p.at("function")) {
            try components.append(p.x.a, try functionComponent(p));
        } else if (p.at("const")) {
            try components.append(p.x.a, try arrowComponent(p));
        } else {
            return p.x.fail(p.tok.line, "'{s}' has no place at the top of a TSX view: a file here holds components", .{p.tok.text});
        }
    }
    if (components.items.len == 0) return p.x.fail(p.tok.line, "no components: a TSX view declares at least one", .{});
    const node = try p.x.a.create(ast.Program);
    node.* = .{ .imports = imports.items, .unions = unions.items, .interfaces = interfaces.items, .components = components.items };
    return node;
}

fn importDecl(p: *Parser) diag.Error!ast.Import {
    const line = p.tok.line;
    try p.expect("import");
    var names: std.ArrayList([]const u8) = .empty;
    var alias: ?[]const u8 = null;
    if (p.at("{")) {
        try p.advance();
        while (!p.at("}")) {
            if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected an imported name", .{});
            try names.append(p.x.a, p.tok.text);
            try p.advance();
            _ = try p.eat(",");
        }
        try p.expect("}");
    } else if (p.at("*")) {
        try p.advance();
        if (!p.at("as")) return p.x.fail(p.tok.line, "expected `as` after `*`", .{});
        try p.advance();
        if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected a binding name", .{});
        alias = p.tok.text;
        try p.advance();
    } else {
        if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected a binding name", .{});
        alias = p.tok.text;
        try p.advance();
    }
    if (!p.at("from")) return p.x.fail(p.tok.line, "expected `from` in an import", .{});
    try p.advance();
    if (p.tok.kind != .string) return p.x.fail(p.tok.line, "expected a module path string", .{});
    const path = p.tok.text;
    try p.advance();
    _ = try p.eat(";");
    return .{ .names = names.items, .alias = alias, .path = path, .line = line };
}

/// `interface Task { id: number; title: string }`: the state's record types.
fn interface(p: *Parser) diag.Error!ast.Interface {
    const line = p.tok.line;
    try p.expect("interface");
    if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected the interface's name, not '{s}'", .{p.tok.text});
    const name = p.tok.text;
    try p.advance();
    if (p.at("<")) return p.x.fail(line, "a generic interface is not in the subset", .{});
    if (p.at("extends")) return p.x.fail(line, "'extends' is not in the subset: repeat the fields", .{});
    return .{ .name = name, .fields = try objectType(p), .line = line };
}

/// `type Task = { … }`: an interface by another name.
/// `type Name = { … }` (an interface) or `type Name = "a" | "b"` (a union).
fn typeDecl(p: *Parser, interfaces: *std.ArrayList(ast.Interface), unions: *std.ArrayList(ast.Union)) diag.Error!void {
    const line = p.tok.line;
    try p.expect("type");
    if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected the type's name, not '{s}'", .{p.tok.text});
    const name = p.tok.text;
    try p.advance();
    try p.expect("=");
    if (p.at("{")) {
        const fields = try objectType(p);
        _ = try p.eat(";");
        try interfaces.append(p.x.a, .{ .name = name, .fields = fields, .line = line });
        return;
    }
    if (p.tok.kind != .string) {
        return p.x.fail(line, "a type here is an object type `type {s} = {{ … }}` or a set of strings `type {s} = \"a\" | \"b\"`", .{ name, name });
    }
    var values: std.ArrayList([]const u8) = .empty;
    while (true) {
        if (p.tok.kind != .string) return p.x.fail(p.tok.line, "a union's value is a string, not '{s}'", .{p.tok.text});
        const v = p.tok.text;
        for (values.items) |seen| if (std.mem.eql(u8, seen, v)) return p.x.fail(p.tok.line, "'{s}' is in '{s}' twice", .{ v, name });
        if (!isTag(v)) return p.x.fail(p.tok.line, "'{s}' is not a name a Zig enum can hold: letters, digits and '_', not starting with a digit", .{v});
        try values.append(p.x.a, v);
        try p.advance();
        if (!p.at("|")) break;
        try p.advance();
    }
    _ = try p.eat(";");
    try unions.append(p.x.a, .{ .name = name, .values = values.items, .line = line });
}

/// Whether a string can be an enum's tag.
fn isTag(v: []const u8) bool {
    if (v.len == 0) return false;
    for (v, 0..) |c, i| {
        if (std.ascii.isAlphabetic(c) or c == '_') continue;
        if (i > 0 and std.ascii.isDigit(c)) continue;
        return false;
    }
    return true;
}

fn objectType(p: *Parser) diag.Error![]ast.Field {
    const line = p.tok.line;
    try p.expect("{");
    var fields: std.ArrayList(ast.Field) = .empty;
    while (!p.at("}")) {
        if (p.tok.kind == .eof) return p.x.fail(line, "unclosed '{{'", .{});
        if (p.at(";") or p.at(",")) {
            try p.advance();
            continue;
        }
        if (p.at("readonly")) try p.advance();
        if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected a field name, not '{s}'", .{p.tok.text});
        const name = p.tok.text;
        const fline = p.tok.line;
        try p.advance();
        var optional = false;
        if (p.at("?")) {
            try p.advance();
            optional = true;
        }
        try p.expect(":");
        const ty = try parseType(p);
        try fields.append(p.x.a, .{ .name = name, .ty = ty, .optional = optional, .line = fline });
        _ = try p.eat(";");
        _ = try p.eat(",");
    }
    try p.expect("}");
    if (fields.items.len == 0) return p.x.fail(line, "an interface has at least one field", .{});
    return fields.items;
}

/// A type the compiler names: `number`, `string`, `boolean`, an interface,
/// `T[]`, or a callback `() => void`.
pub fn parseType(p: *Parser) diag.Error!ast.Type {
    const line = p.tok.line;
    if (p.at("(")) {
        try p.advance();
        if (try p.eat(")")) {
            try p.expect("=>");
            if (p.tok.kind != .ident or !std.mem.eql(u8, p.tok.text, "void")) return p.x.fail(line, "a callback here returns nothing: `() => void`", .{});
            try p.advance();
            return .{ .callback = {} };
        }
        // One argument: `(task: Task) => void`.
        if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected an argument's name here", .{});
        try p.advance();
        try p.expect(":");
        const arg = try parseType(p);
        if (p.at(",")) return p.x.fail(p.tok.line, "a callback here takes one argument", .{});
        try p.expect(")");
        try p.expect("=>");
        if (p.tok.kind != .ident or !std.mem.eql(u8, p.tok.text, "void")) return p.x.fail(line, "a callback here returns nothing: `(t: Task) => void`", .{});
        try p.advance();
        const inner = try p.x.a.create(ast.Type);
        inner.* = arg;
        return .{ .callback_of = inner };
    }
    if (p.tok.kind != .ident) return p.x.fail(line, "expected a type, not '{s}'", .{p.tok.text});
    const name = p.tok.text;
    try p.advance();
    var ty: ast.Type = if (std.mem.eql(u8, name, "number")) .number else if (std.mem.eql(u8, name, "string")) .string else if (std.mem.eql(u8, name, "boolean")) .boolean else if (std.mem.eql(u8, name, "children") or std.mem.eql(u8, name, "ReactNode") or std.mem.eql(u8, name, "React.ReactNode")) .children else if (std.mem.eql(u8, name, "Array")) return p.x.fail(line, "write `T[]` for a list", .{}) else if (std.mem.eql(u8, name, "any") or std.mem.eql(u8, name, "unknown") or std.mem.eql(u8, name, "object") or std.mem.eql(u8, name, "undefined")) return p.x.fail(line, "'{s}' is not in the subset: a type here is number, string, boolean, an interface or T[]", .{name}) else .{ .name = name };
    while (p.at("[")) {
        try p.advance();
        try p.expect("]");
        const inner = try p.x.a.create(ast.Type);
        inner.* = ty;
        ty = .{ .array = inner };
    }
    if (p.at("|") or p.at("&")) return p.x.fail(p.tok.line, "a union of types is not in the subset", .{});
    return ty;
}

fn functionComponent(p: *Parser) diag.Error!ast.Component {
    const line = p.tok.line;
    try p.expect("function");
    if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected a component's name, not '{s}'", .{p.tok.text});
    const name = p.tok.text;
    try p.advance();
    const props = try componentParams(p);
    const body = try block(p);
    return .{ .name = name, .body = body, .props = props, .line = line };
}

/// A component's one parameter: `()`, or `({ a, b }: { a: T; b: () => void })`
/// whose names are the props.
fn componentParams(p: *Parser) diag.Error![]ast.Prop {
    const line = p.tok.line;
    try p.expect("(");
    if (try p.eat(")")) return &.{};
    if (!p.at("{")) return p.x.fail(line, "a component takes its props destructured: `({{ task }}: {{ task: Task }})`", .{});
    try p.advance();
    var names: std.ArrayList([]const u8) = .empty;
    while (!p.at("}")) {
        if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected a prop's name, not '{s}'", .{p.tok.text});
        try names.append(p.x.a, p.tok.text);
        try p.advance();
        _ = try p.eat(",");
    }
    try p.expect("}");
    var typed: std.ArrayList(ast.Prop) = .empty;
    if (!p.at(":")) {
        for (names.items) |n| try typed.append(p.x.a, .{ .name = n, .line = line });
        try p.expect(")");
        return typed.items;
    }
    try p.advance();
    if (!p.at("{")) return p.x.fail(p.tok.line, "a component's props have a type: `{{ {s}: Task, … }}`", .{names.items[0]});
    const fields = try objectType(p);
    for (names.items) |n| {
        var found = false;
        for (fields) |f| if (std.mem.eql(u8, f.name, n)) {
            found = true;
            try typed.append(p.x.a, .{ .name = n, .ty = f.ty, .line = line });
        };
        if (!found) return p.x.fail(line, "prop '{s}' has no type in the component's parameter", .{n});
    }
    try p.expect(")");
    return typed.items;
}

fn arrowComponent(p: *Parser) diag.Error!ast.Component {
    const line = p.tok.line;
    try p.expect("const");
    if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected a component's name, not '{s}'", .{p.tok.text});
    const name = p.tok.text;
    try p.advance();
    if (p.at(":")) {
        try p.advance();
        try skipType(p);
    }
    try p.expect("=");
    const e = try expressions.parse(p, 0);
    _ = try p.eat(";");
    return switch (e.kind) {
        .arrow => |a| .{ .name = name, .body = a.body, .params = a.params, .line = line },
        else => p.x.fail(line, "'{s}' is not a component: a component is an arrow returning JSX", .{name}),
    };
}

pub fn block(p: *Parser) diag.Error!*ast.Stmt {
    const line = p.tok.line;
    try p.expect("{");
    var stmts: std.ArrayList(*ast.Stmt) = .empty;
    while (true) {
        if (p.at("}")) break;
        if (p.tok.kind == .eof) return p.x.fail(line, "unclosed '{{'", .{});
        try stmts.append(p.x.a, try stmt(p));
    }
    try p.expect("}");
    return p.newStmt(.{ .block = stmts.items }, line);
}

pub fn stmt(p: *Parser) diag.Error!*ast.Stmt {
    if (p.at("{")) return block(p);
    if (p.at(";")) {
        const line = p.tok.line;
        try p.advance();
        return p.newStmt(.empty, line);
    }
    if (p.at("const") or p.at("let") or p.at("var")) return varStmt(p);
    if (p.at("if")) return ifStmt(p);
    if (p.at("for")) return forStmt(p);
    if (p.at("while")) return whileStmt(p);
    if (p.at("switch")) return switchStmt(p);
    if (p.at("return")) return returnStmt(p);
    if (p.at("function")) return localFunction(p);
    if (p.at("try") or p.at("class") or p.at("throw"))
        return p.x.fail(p.tok.line, "'{s}' has no rendering in a TSX view yet", .{p.tok.text});
    const line = p.tok.line;
    const e = try expressions.parse(p, 0);
    _ = try p.eat(";");
    return p.newStmt(.{ .expr = e }, line);
}

/// `function add() { … }` in a component: a handler other elements share,
/// `onPress={add}`. It takes no arguments and renders nothing itself.
fn localFunction(p: *Parser) diag.Error!*ast.Stmt {
    const line = p.tok.line;
    try p.expect("function");
    if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected the function's name, not '{s}'", .{p.tok.text});
    const name = p.tok.text;
    try p.advance();
    const params = try p.params();
    if (params.len != 0) return p.x.fail(line, "a function in a view takes no arguments: it is an event handler, onPress={{{s}}}", .{name});
    if (p.at(":")) {
        try p.advance();
        try skipType(p);
    }
    const body = try block(p);
    return p.newStmt(.{ .fn_ = .{ .name = name, .body = body } }, line);
}

fn varStmt(p: *Parser) diag.Error!*ast.Stmt {
    const line = p.tok.line;
    const is_const = p.at("const");
    try p.advance();
    if (p.tok.kind != .ident) {
        return p.x.fail(p.tok.line, "a declaration here binds one name, not '{s}'", .{p.tok.text});
    }
    const name = p.tok.text;
    try p.advance();
    var ty: ?ast.Type = null;
    if (p.at(":")) {
        try p.advance();
        ty = try parseType(p);
    }
    var value: ?*ast.Expr = null;
    if (try p.eat("=")) value = try expressions.parse(p, 0);
    _ = try p.eat(";");
    const decl: ast.Decl = .{ .name = name, .ty = ty, .value = value };
    if (is_const) return p.newStmt(.{ .const_ = decl }, line);
    return p.newStmt(.{ .let_ = decl }, line);
}

fn ifStmt(p: *Parser) diag.Error!*ast.Stmt {
    const line = p.tok.line;
    try p.expect("if");
    try p.expect("(");
    const cond = try expressions.parse(p, 0);
    try p.expect(")");
    const then = try stmt(p);
    var els: ?*ast.Stmt = null;
    if (try p.eat("else")) els = try stmt(p);
    return p.newStmt(.{ .if_ = .{ .cond = cond, .then = then, .els = els } }, line);
}

fn switchStmt(p: *Parser) diag.Error!*ast.Stmt {
    const line = p.tok.line;
    try p.expect("switch");
    try p.expect("(");
    const expr = try expressions.parse(p, 0);
    try p.expect(")");
    try p.expect("{");
    var cases: std.ArrayList(ast.SwitchCase) = .empty;
    while (!p.at("}")) {
        if (p.tok.kind == .eof) return p.x.fail(line, "unclosed switch", .{});
        if (p.at(";")) {
            try p.advance();
            continue;
        }
        var value: ?*ast.Expr = null;
        if (p.at("case")) {
            try p.advance();
            value = try expressions.parse(p, 0);
            try p.expect(":");
        } else if (p.at("default")) {
            try p.advance();
            try p.expect(":");
        } else return p.x.fail(p.tok.line, "expected 'case' or 'default' in switch", .{});
        var stmts: std.ArrayList(*ast.Stmt) = .empty;
        while (!p.at("case") and !p.at("default") and !p.at("}")) {
            if (p.tok.kind == .eof) return p.x.fail(line, "unclosed switch", .{});
            if (p.at(";")) {
                try p.advance();
                continue;
            }
            try stmts.append(p.x.a, try stmt(p));
        }
        if (stmts.items.len == 0) try stmts.append(p.x.a, try p.newStmt(.{ .empty = {} }, line));
        const body = try p.x.a.create(ast.Stmt);
        body.* = .{ .kind = .{ .block = stmts.items }, .line = line };
        try cases.append(p.x.a, .{ .value = value, .body = body, .line = line });
    }
    try p.expect("}");
    const node = try p.x.a.create(ast.Stmt);
    node.* = .{ .kind = .{ .switch_ = .{ .expr = expr, .cases = cases.items } }, .line = line };
    return node;
}

fn whileStmt(p: *Parser) diag.Error!*ast.Stmt {
    const line = p.tok.line;
    try p.expect("while");
    try p.expect("(");
    const cond = try expressions.parse(p, 0);
    try p.expect(")");
    const body = try stmt(p);
    return p.newStmt(.{ .while_ = .{ .cond = cond, .body = body } }, line);
}

fn forStmt(p: *Parser) diag.Error!*ast.Stmt {
    const line = p.tok.line;
    try p.expect("for");
    try p.expect("(");
    if (p.at("const") or p.at("let") or p.at("var")) try p.advance();
    if (p.tok.kind != .ident) {
        return p.x.fail(p.tok.line, "a for loop here binds one name, not '{s}'", .{p.tok.text});
    }
    const item = p.tok.text;
    try p.advance();
    var index: ?[]const u8 = null;
    if (p.at(",")) {
        try p.advance();
        if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected an index name", .{});
        index = p.tok.text;
        try p.advance();
    }
    if (!p.at("of") and !p.at("in")) {
        return p.x.fail(p.tok.line, "a for loop here is 'for (const x of list)' or 'for (const x, i of list)'", .{});
    }
    try p.advance();
    const iter = try expressions.parse(p, 0);
    try p.expect(")");
    const body = try stmt(p);
    return p.newStmt(.{ .for_of = .{ .item = item, .index = index, .iter = iter, .body = body } }, line);
}

fn returnStmt(p: *Parser) diag.Error!*ast.Stmt {
    const line = p.tok.line;
    try p.expect("return");
    var value: ?*ast.Expr = null;
    if (!p.at(";") and !p.at("}")) value = try expressions.parse(p, 0);
    _ = try p.eat(";");
    return p.newStmt(.{ .return_ = value }, line);
}
