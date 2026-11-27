//! Expressions, by precedence climbing: the operators, calls, members, arrows
//! and template literals a view's code is made of.
const std = @import("std");
const ast = @import("ast.zig");
const parser = @import("parse.zig");
const jsx = @import("parse_jsx.zig");
const diag = @import("diag.zig");
const token = @import("token.zig");

const Power = struct { l: u8, r: u8, op: ast.Bin };

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

fn power(text: []const u8) ?Power {
    const t = text;
    if (eq(t, "||") or eq(t, "??")) return .{ .l = 1, .r = 2, .op = .or_ };
    if (eq(t, "&&")) return .{ .l = 2, .r = 3, .op = .and_ };
    if (eq(t, "==") or eq(t, "===")) return .{ .l = 3, .r = 4, .op = .eq };
    if (eq(t, "!=") or eq(t, "!==")) return .{ .l = 3, .r = 4, .op = .ne };
    if (eq(t, "<")) return .{ .l = 4, .r = 5, .op = .lt };
    if (eq(t, "<=")) return .{ .l = 4, .r = 5, .op = .le };
    if (eq(t, ">")) return .{ .l = 4, .r = 5, .op = .gt };
    if (eq(t, ">=")) return .{ .l = 4, .r = 5, .op = .ge };
    if (eq(t, "+")) return .{ .l = 5, .r = 6, .op = .add };
    if (eq(t, "-")) return .{ .l = 5, .r = 6, .op = .sub };
    if (eq(t, "*")) return .{ .l = 6, .r = 7, .op = .mul };
    if (eq(t, "/")) return .{ .l = 6, .r = 7, .op = .div };
    if (eq(t, "%")) return .{ .l = 6, .r = 7, .op = .mod };
    return null;
}

pub fn parse(p: *parser.Parser, min_bp: u8) diag.Error!*ast.Expr {
    var lhs = try unary(p);
    // `i = i + 1`: the lowest precedence, right associative.
    if (min_bp == 0 and p.at("=")) {
        const line = p.tok.line;
        try p.advance();
        const value = try parse(p, 0);
        return p.newExpr(.{ .assign = .{ .target = lhs, .value = value } }, line);
    }
    while (true) {
        if (p.tok.kind != .punct) break;
        const pw = power(p.tok.text) orelse break;
        if (pw.l < min_bp) break;
        const line = p.tok.line;
        try p.advance();
        const rhs = try parse(p, pw.r);
        lhs = try p.newExpr(.{ .binary = .{ .op = pw.op, .l = lhs, .r = rhs } }, line);
    }
    if (min_bp == 0 and p.at("?")) {
        const line = p.tok.line;
        try p.advance();
        const t = try parse(p, 0);
        try p.expect(":");
        const f = try parse(p, 0);
        return p.newExpr(.{ .ternary = .{ .cond = lhs, .t = t, .f = f } }, line);
    }
    return lhs;
}

fn unary(p: *parser.Parser) diag.Error!*ast.Expr {
    const line = p.tok.line;
    if (p.at("!")) {
        try p.advance();
        return p.newExpr(.{ .unary = .{ .op = .not, .val = try unary(p) } }, line);
    }
    if (p.at("-")) {
        try p.advance();
        return p.newExpr(.{ .unary = .{ .op = .neg, .val = try unary(p) } }, line);
    }
    if (p.at("+")) {
        try p.advance();
        return p.newExpr(.{ .unary = .{ .op = .pos, .val = try unary(p) } }, line);
    }
    return postfix(p);
}

fn postfix(p: *parser.Parser) diag.Error!*ast.Expr {
    var e = try primary(p);
    while (true) {
        if (p.at(".") or p.at("?.")) {
            const line = p.tok.line;
            try p.advance();
            if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected a member's name, not '{s}'", .{p.tok.text});
            const name = p.tok.text;
            try p.advance();
            e = try p.newExpr(.{ .member = .{ .obj = e, .name = name } }, line);
        } else if (p.at("(") or (p.at("<") and e.kind == .ident)) {
            var type_args: []ast.Type = &.{};
            if (p.at("<")) {
                const saved = p.save();
                const msg = p.x.msg;
                const msg_line = p.x.line;
                // `<` after a name is type arguments only when a `(` follows
                // the `>`; otherwise it compares (`i < 3`).
                const parsed = typeArgs(p) catch {
                    p.restore(saved);
                    p.x.msg = msg;
                    p.x.line = msg_line;
                    break;
                };
                if (!p.at("(")) {
                    p.restore(saved);
                    p.x.msg = msg;
                    p.x.line = msg_line;
                    break;
                }
                type_args = parsed;
            }
            const line = p.tok.line;
            try p.advance();
            var args: std.ArrayList(*ast.Expr) = .empty;
            while (!p.at(")")) {
                try args.append(p.x.a, try parse(p, 0));
                if (!try p.eat(",")) break;
            }
            try p.expect(")");
            e = try p.newExpr(.{ .call = .{ .callee = e, .args = args.items, .type_args = type_args } }, line);
        } else if (p.at("[")) {
            const line = p.tok.line;
            try p.advance();
            const idx = try parse(p, 0);
            try p.expect("]");
            e = try p.newExpr(.{ .index = .{ .obj = e, .idx = idx } }, line);
        } else if (p.at("!")) {
            // TS's non-null assertion: the value, as is.
            try p.advance();
        } else if (p.at("as")) {
            try p.advance();
            try parser.skipType(p);
        } else break;
    }
    return e;
}

fn primary(p: *parser.Parser) diag.Error!*ast.Expr {
    const line = p.tok.line;
    switch (p.tok.kind) {
        .number => {
            const n = std.fmt.parseFloat(f64, p.tok.text) catch return p.x.fail(line, "'{s}' is not a number", .{p.tok.text});
            const decimal = std.mem.indexOfScalar(u8, p.tok.text, '.') != null;
            try p.advance();
            return p.newExpr(if (decimal) .{ .decimal = n } else .{ .number = n }, line);
        },
        .string => {
            const s = p.tok.text;
            try p.advance();
            return p.newExpr(.{ .string = s }, line);
        },
        .template => {
            const parts = try templateParts(p, p.tok);
            try p.advance();
            return p.newExpr(.{ .template = parts }, line);
        },
        .ident => return ident(p),
        .punct => {
            if (p.at("(")) return parenOrArrow(p);
            if (p.at("[")) return array(p);
            if (p.at("{")) return object(p);
            if (p.at("<")) return p.newExpr(.{ .jsx = try jsx.element(p, false) }, line);
        },
        .eof => return p.x.fail(line, "expected an expression, not the end", .{}),
        else => {},
    }
    return p.x.fail(line, "expected an expression, not '{s}'", .{p.tok.text});
}

fn ident(p: *parser.Parser) diag.Error!*ast.Expr {
    const line = p.tok.line;
    const name = p.tok.text;
    if (eq(name, "true") or eq(name, "false")) {
        try p.advance();
        return p.newExpr(.{ .boolean = eq(name, "true") }, line);
    }
    if (eq(name, "null") or eq(name, "undefined")) {
        try p.advance();
        return p.newExpr(.{ .null = {} }, line);
    }
    try p.advance();
    if (p.at("=>")) {
        try p.advance();
        const body = try arrowBody(p);
        const params = try p.x.a.alloc([]const u8, 1);
        params[0] = name;
        return p.newExpr(.{ .arrow = .{ .params = params, .body = body } }, line);
    }
    return p.newExpr(.{ .ident = name }, line);
}

fn parenOrArrow(p: *parser.Parser) diag.Error!*ast.Expr {
    const line = p.tok.line;
    const saved = p.save();
    const msg = p.x.msg;
    const msg_line = p.x.line;
    if (arrowTail(p, line)) |e| return e else |_| {}
    p.restore(saved);
    p.x.msg = msg;
    p.x.line = msg_line;
    try p.expect("(");
    const e = try parse(p, 0);
    try p.expect(")");
    return e;
}

fn arrowTail(p: *parser.Parser, line: u32) diag.Error!*ast.Expr {
    const params = try p.params();
    try p.expect("=>");
    const body = try arrowBody(p);
    return p.newExpr(.{ .arrow = .{ .params = params, .body = body } }, line);
}

fn arrowBody(p: *parser.Parser) diag.Error!*ast.Stmt {
    if (p.at("{")) return parser.block(p);
    const line = p.tok.line;
    const e = try parse(p, 0);
    return p.newStmt(.{ .return_ = e }, line);
}

fn array(p: *parser.Parser) diag.Error!*ast.Expr {
    const line = p.tok.line;
    try p.expect("[");
    var items: std.ArrayList(ast.ArrayItem) = .empty;
    while (!p.at("]")) {
        if (p.tok.kind == .eof) return p.x.fail(line, "unclosed '['", .{});
        if (p.at("...")) {
            try p.advance();
            try items.append(p.x.a, .{ .spread = try parse(p, 0) });
        } else try items.append(p.x.a, .{ .expr = try parse(p, 0) });
        if (!try p.eat(",")) break;
    }
    try p.expect("]");
    return p.newExpr(.{ .array = items.items }, line);
}

/// `<Task[]>`: the types a call names, as `signal<Task[]>([])` does.
fn typeArgs(p: *parser.Parser) diag.Error![]ast.Type {
    try p.expect("<");
    var tys: std.ArrayList(ast.Type) = .empty;
    while (true) {
        try tys.append(p.x.a, try parser.parseType(p));
        if (!try p.eat(",")) break;
    }
    try p.expect(">");
    return tys.items;
}

/// `{ id: 1, title: "x" }`, or `{ ...other, done: true }`.
fn object(p: *parser.Parser) diag.Error!*ast.Expr {
    const line = p.tok.line;
    try p.expect("{");
    var lit: ast.ObjectLit = .{};
    if (p.at("...")) {
        try p.advance();
        lit.spread = try parse(p, 0);
        if (!try p.eat(",")) {
            try p.expect("}");
            return p.newExpr(.{ .object = lit }, line);
        }
    }
    var fields: std.ArrayList(ast.ObjectField) = .empty;
    while (!p.at("}")) {
        if (p.tok.kind == .eof) return p.x.fail(line, "unclosed '{{'", .{});
        if (p.at("...")) return p.x.fail(p.tok.line, "a spread comes first in an object literal: `{{ ...other, field: value }}`", .{});
        if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected a field name, not '{s}'", .{p.tok.text});
        const name = p.tok.text;
        const fline = p.tok.line;
        try p.advance();
        if (!p.at(":")) return p.x.fail(fline, "write `{s}: {s}`: a shorthand field is not in the subset", .{ name, name });
        try p.advance();
        const value = try parse(p, 0);
        try fields.append(p.x.a, .{ .name = name, .value = value, .line = fline });
        if (!try p.eat(",")) break;
    }
    try p.expect("}");
    lit.fields = fields.items;
    return p.newExpr(.{ .object = lit }, line);
}

fn templateParts(p: *parser.Parser, tok: token.Token) diag.Error![]ast.Part {
    const raw = tok.text;
    var parts: std.ArrayList(ast.Part) = .empty;
    var i: usize = 0;
    var text_start: usize = 0;
    while (i < raw.len) {
        if (raw[i] == '\\' and i + 1 < raw.len) {
            i += 2;
            continue;
        }
        if (raw[i] == '$' and i + 1 < raw.len and raw[i + 1] == '{') {
            if (i > text_start) try parts.append(p.x.a, .{ .text = try unescape(p, raw[text_start..i]) });
            var j = i + 2;
            var depth: usize = 1;
            while (j < raw.len) : (j += 1) {
                if (raw[j] == '{') depth += 1;
                if (raw[j] == '}') {
                    depth -= 1;
                    if (depth == 0) break;
                }
            }
            if (j >= raw.len) return p.x.fail(tok.line, "unclosed '${{' in a template literal", .{});
            var sub = try parser.Parser.init(p.x, raw[i + 2 .. j]);
            try parts.append(p.x.a, .{ .expr = try parse(&sub, 0) });
            i = j + 1;
            text_start = i;
            continue;
        }
        i += 1;
    }
    if (text_start < raw.len) try parts.append(p.x.a, .{ .text = try unescape(p, raw[text_start..]) });
    return parts.items;
}

fn unescape(p: *parser.Parser, s: []const u8) diag.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c != '\\' or i + 1 >= s.len) {
            try out.append(p.x.a, c);
            continue;
        }
        i += 1;
        try out.append(p.x.a, switch (s[i]) {
            'n' => '\n',
            't' => '\t',
            'r' => '\r',
            else => s[i],
        });
    }
    return out.items;
}
