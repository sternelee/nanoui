//! JSX elements: `<View class="row">{x}</View>`, with props and children.
//!
//! The lexer's mode is what makes text possible: inside an element it reads
//! text up to `<` or `{`. `element` leaves the lexer ready for its caller —
//! the next child's text when it is a child, TypeScript when it is the root.
const std = @import("std");
const ast = @import("ast.zig");
const parser = @import("parse.zig");
const expressions = @import("parse_expr.zig");
const diag = @import("diag.zig");

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

pub fn element(p: *parser.Parser, in_children: bool) diag.Error!*ast.Jsx {
    const line = p.tok.line;
    try p.expect("<");
    if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected an element's name, not '{s}'", .{p.tok.text});
    const name = p.tok.text;
    try p.advance();

    var props: std.ArrayList(ast.JsxProp) = .empty;
    while (!p.at(">") and !p.at("/")) {
        if (p.tok.kind == .eof) return p.x.fail(line, "unclosed <{s}>", .{name});
        if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected a prop name in <{s}>, not '{s}'", .{ name, p.tok.text });
        const prop_name = p.tok.text;
        const prop_line = p.tok.line;
        try p.advance();
        var value: ?*ast.Expr = null;
        if (try p.eat("=")) value = try propValue(p, prop_name);
        try props.append(p.x.a, .{ .name = prop_name, .value = value, .line = prop_line });
    }

    var children: std.ArrayList(ast.JsxChild) = .empty;
    if (try p.eat("/")) {
        if (in_children) p.lex.setMode(.jsx_text);
        try p.expect(">");
    } else {
        p.lex.setMode(.jsx_text);
        try p.expect(">");
        try childrenLoop(p, name, &children, in_children);
    }

    const node = try p.x.a.create(ast.Jsx);
    node.* = .{ .name = name, .props = props.items, .children = children.items, .line = line };
    return node;
}

fn propValue(p: *parser.Parser, name: []const u8) diag.Error!*ast.Expr {
    const line = p.tok.line;
    switch (p.tok.kind) {
        .string => {
            const s = p.tok.text;
            try p.advance();
            return p.newExpr(.{ .string = s }, line);
        },
        .number => {
            const n = std.fmt.parseFloat(f64, p.tok.text) catch return p.x.fail(line, "'{s}' is not a number", .{p.tok.text});
            const decimal = std.mem.indexOfScalar(u8, p.tok.text, '.') != null;
            try p.advance();
            return p.newExpr(if (decimal) .{ .decimal = n } else .{ .number = n }, line);
        },
        else => {},
    }
    if (!p.at("{")) return p.x.fail(p.tok.line, "expected a value for '{s}', not '{s}'", .{ name, p.tok.text });
    try p.advance();
    const e = try expressions.parse(p, 0);
    try p.expect("}");
    return e;
}

fn childrenLoop(p: *parser.Parser, name: []const u8, children: *std.ArrayList(ast.JsxChild), in_children: bool) diag.Error!void {
    while (true) {
        if (p.tok.kind == .eof) return p.x.fail(p.tok.line, "unclosed <{s}>", .{name});
        if (p.tok.kind == .jsx_text) {
            if (p.tok.text.len > 0) try children.append(p.x.a, .{ .text = p.tok.text });
            try p.advance();
            continue;
        }
        if (p.tok.kind == .punct and eq(p.tok.text, "<")) {
            if (try closing(p, name, in_children)) return;
            const child = try element(p, true);
            try children.append(p.x.a, .{ .element = child });
            continue;
        }
        if (p.tok.kind == .punct and eq(p.tok.text, "{")) {
            try p.advance();
            const e = try expressions.parse(p, 0);
            p.lex.setMode(.jsx_text);
            try p.expect("}");
            try children.append(p.x.a, .{ .expr = e });
            continue;
        }
        return p.x.fail(p.tok.line, "unexpected '{s}' inside <{s}>", .{ p.tok.text, name });
    }
}

/// A closing tag, `</Name>`, when the `<` at hand starts one. Leaves the
/// lexer as the caller needs it.
fn closing(p: *parser.Parser, name: []const u8, in_children: bool) diag.Error!bool {
    const saved = p.save();
    const msg = p.x.msg;
    const msg_line = p.x.line;
    try p.advance();
    if (!p.at("/")) {
        p.restore(saved);
        p.x.msg = msg;
        p.x.line = msg_line;
        return false;
    }
    try p.advance();
    if (p.tok.kind != .ident) return p.x.fail(p.tok.line, "expected the element's name after '</', not '{s}'", .{p.tok.text});
    const close = p.tok.text;
    try p.advance();
    if (!eq(close, name)) return p.x.fail(p.tok.line, "'</{s}>' closes <{s}>", .{ close, name });
    if (in_children) p.lex.setMode(.jsx_text);
    try p.expect(">");
    return true;
}
