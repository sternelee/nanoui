//! Tokens of the TSX subset: identifiers, numbers, strings, template literals,
//! punctuation and, between elements, JSX's text.
//!
//! The lexer has two modes. `normal` is TypeScript. `jsx_text` reads the text
//! inside an element, up to the `<` or `{` that ends it; the parser switches
//! modes with `setMode`, as the element tree needs.
const std = @import("std");
const diag = @import("diag.zig");

pub const Kind = enum { ident, number, string, template, punct, jsx_text, eof };

pub const Token = struct {
    kind: Kind,
    /// The token's text: unescaped for strings, the inner text for templates,
    /// the operator for punctuation.
    text: []const u8,
    line: u32,
};

pub const Mode = enum { normal, jsx_text };

pub const Lexer = struct {
    x: *diag.Ctx,
    src: []const u8,
    pos: usize = 0,
    line: u32 = 1,
    mode: Mode = .normal,

    pub const State = struct { pos: usize, line: u32, mode: Mode };

    pub fn init(x: *diag.Ctx, src: []const u8) Lexer {
        return .{ .x = x, .src = src };
    }

    pub fn save(l: *const Lexer) State {
        return .{ .pos = l.pos, .line = l.line, .mode = l.mode };
    }

    pub fn restore(l: *Lexer, s: State) void {
        l.pos = s.pos;
        l.line = s.line;
        l.mode = s.mode;
    }

    pub fn setMode(l: *Lexer, m: Mode) void {
        l.mode = m;
    }

    pub fn next(l: *Lexer) diag.Error!Token {
        if (l.mode == .jsx_text) return l.jsxText();
        try l.skipSpace();
        if (l.pos >= l.src.len) return .{ .kind = .eof, .text = "", .line = l.line };
        const c = l.src[l.pos];
        if (isIdentStart(c)) return l.ident();
        if (std.ascii.isDigit(c)) return l.number();
        if (c == '"' or c == '\'') return l.string(c);
        if (c == '`') return l.template();
        return l.punct();
    }

    fn skipSpace(l: *Lexer) diag.Error!void {
        while (l.pos < l.src.len) {
            const c = l.src[l.pos];
            if (c == '\n') {
                l.line += 1;
                l.pos += 1;
            } else if (c == ' ' or c == '\t' or c == '\r') {
                l.pos += 1;
            } else if (c == '/' and l.pos + 1 < l.src.len and l.src[l.pos + 1] == '/') {
                while (l.pos < l.src.len and l.src[l.pos] != '\n') l.pos += 1;
            } else if (c == '/' and l.pos + 1 < l.src.len and l.src[l.pos + 1] == '*') {
                const start = l.line;
                l.pos += 2;
                while (l.pos + 1 < l.src.len and !(l.src[l.pos] == '*' and l.src[l.pos + 1] == '/')) {
                    if (l.src[l.pos] == '\n') l.line += 1;
                    l.pos += 1;
                }
                if (l.pos + 1 >= l.src.len) return l.x.fail(start, "unclosed comment", .{});
                l.pos += 2;
            } else break;
        }
    }

    fn ident(l: *Lexer) Token {
        const start = l.pos;
        while (l.pos < l.src.len and isIdentChar(l.src[l.pos])) l.pos += 1;
        return .{ .kind = .ident, .text = l.src[start..l.pos], .line = l.line };
    }

    fn number(l: *Lexer) Token {
        const start = l.pos;
        while (l.pos < l.src.len and std.ascii.isDigit(l.src[l.pos])) l.pos += 1;
        if (l.pos + 1 < l.src.len and l.src[l.pos] == '.' and std.ascii.isDigit(l.src[l.pos + 1])) {
            l.pos += 1;
            while (l.pos < l.src.len and std.ascii.isDigit(l.src[l.pos])) l.pos += 1;
        }
        return .{ .kind = .number, .text = l.src[start..l.pos], .line = l.line };
    }

    fn string(l: *Lexer, quote: u8) diag.Error!Token {
        const line = l.line;
        l.pos += 1;
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(l.x.a);
        while (l.pos < l.src.len and l.src[l.pos] != quote) {
            const c = l.src[l.pos];
            if (c == '\n') return l.x.fail(line, "a string ends before the line does", .{});
            if (c == '\\' and l.pos + 1 < l.src.len) {
                l.pos += 1;
                try out.append(l.x.a, unescape(l.src[l.pos]));
            } else try out.append(l.x.a, c);
            l.pos += 1;
        }
        if (l.pos >= l.src.len) return l.x.fail(line, "unclosed string", .{});
        l.pos += 1;
        return .{ .kind = .string, .text = out.items, .line = line };
    }

    fn template(l: *Lexer) diag.Error!Token {
        const line = l.line;
        l.pos += 1;
        const start = l.pos;
        while (l.pos < l.src.len and l.src[l.pos] != '`') {
            if (l.src[l.pos] == '\\' and l.pos + 1 < l.src.len) l.pos += 1;
            if (l.src[l.pos] == '\n') l.line += 1;
            l.pos += 1;
        }
        if (l.pos >= l.src.len) return l.x.fail(line, "unclosed template literal", .{});
        const inner = l.src[start..l.pos];
        l.pos += 1;
        return .{ .kind = .template, .text = inner, .line = line };
    }

    fn punct(l: *Lexer) Token {
        const line = l.line;
        const two = [_][]const u8{ "=>", "===", "!==", "==", "!=", "<=", ">=", "&&", "||", "??", "+=", "-=", "++", "--", "?.", "..." };
        for (two) |op| {
            if (std.mem.startsWith(u8, l.src[l.pos..], op)) {
                l.pos += op.len;
                return .{ .kind = .punct, .text = op, .line = line };
            }
        }
        const t: []const u8 = l.src[l.pos .. l.pos + 1];
        l.pos += 1;
        return .{ .kind = .punct, .text = t, .line = line };
    }

    /// JSX's text: everything up to the `<` or `{` that ends it, with runs of
    /// whitespace collapsed, so a line break and its indentation read as one
    /// space. Returns the `<` or `{` itself as punctuation when the text is
    /// empty there, and switches back to TypeScript for it.
    fn jsxText(l: *Lexer) diag.Error!Token {
        if (l.pos >= l.src.len) return .{ .kind = .eof, .text = "", .line = l.line };
        const c = l.src[l.pos];
        if (c == '<' or c == '{') {
            l.mode = .normal;
            l.pos += 1;
            return .{ .kind = .punct, .text = if (c == '<') "<" else "{", .line = l.line };
        }
        const line = l.line;
        const start = l.pos;
        while (l.pos < l.src.len and l.src[l.pos] != '<' and l.src[l.pos] != '{') {
            if (l.src[l.pos] == '\n') l.line += 1;
            l.pos += 1;
        }
        return .{ .kind = .jsx_text, .text = try collapse(l.x, l.src[start..l.pos]), .line = line };
    }
};

/// JSX's text: runs of whitespace are one space, and the whitespace that
/// holds a line break at either end is the indentation, so it goes.
fn collapse(x: *diag.Ctx, s: []const u8) diag.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    var lead_break = false;
    while (i < s.len and isSpace(s[i])) : (i += 1) {
        if (s[i] == '\n') lead_break = true;
    }
    if (i > 0 and !lead_break) try out.append(x.a, ' ');
    var space = false;
    var space_break = false;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (isSpace(c)) {
            space = true;
            if (c == '\n') space_break = true;
            continue;
        }
        if (space) try out.append(x.a, ' ');
        space = false;
        space_break = false;
        try out.append(x.a, c);
    }
    if (space and !space_break) try out.append(x.a, ' ');
    return out.items;
}

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r';
}

fn unescape(c: u8) u8 {
    return switch (c) {
        'n' => '\n',
        't' => '\t',
        'r' => '\r',
        '0' => 0,
        else => c,
    };
}

fn isIdentStart(c: u8) bool {
    return std.ascii.isAlphabetic(c) or c == '_' or c == '$';
}

fn isIdentChar(c: u8) bool {
    return isIdentStart(c) or std.ascii.isDigit(c);
}
