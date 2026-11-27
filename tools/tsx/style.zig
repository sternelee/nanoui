//! Tailwind's classes, as nanoui draws them: a box's chain of `Div` methods
//! and a text's `TextStyle`.
//!
//! The subset is deliberate and small: a class outside it is an error naming
//! the class, not a silent no-op.
const std = @import("std");
const diag = @import("diag.zig");

pub const TextBits = struct {
    size: ?f32 = null,
    weight: ?[]const u8 = null,
    color: ?u32 = null,
    theme_color: ?[]const u8 = null,
    mono: bool = false,
    wrap: bool = false,
    truncate: bool = false,
    tabular: bool = false,

    pub fn merge(inherited: TextBits, own: TextBits) TextBits {
        return .{
            .size = own.size orelse inherited.size,
            .weight = own.weight orelse inherited.weight,
            .color = own.color orelse inherited.color,
            .theme_color = own.theme_color orelse inherited.theme_color,
            .mono = own.mono or inherited.mono,
            .wrap = own.wrap or inherited.wrap,
            .truncate = own.truncate or inherited.truncate,
            .tabular = own.tabular or inherited.tabular,
        };
    }
};

pub const Who = enum { box, text };

pub const Style = struct {
    /// The `Div` calls, in order: `.row()`, `.gap(8)`, `.bg(ui.Color.hex(0x2563eb))`.
    calls: std.ArrayList([]const u8) = .empty,
    text: TextBits = .{},
    hover: ?u32 = null,
    border_color: ?u32 = null,
    border_theme: ?[]const u8 = null,
    border_width: ?f32 = null,
};

pub fn parse(x: *diag.Ctx, classes: []const u8, who: Who, line: u32) diag.Error!Style {
    const a = x.a;
    var s: Style = .{};
    var it = std.mem.tokenizeAny(u8, classes, " \t\n\r");
    while (it.next()) |tok| {
        if (std.mem.startsWith(u8, tok, "hover:")) {
            const rest = tok["hover:".len..];
            if (std.mem.startsWith(u8, rest, "bg-")) {
                const c = color(rest["bg-".len..]) orelse return x.fail(line, "'{s}' has no colour here", .{rest});
                s.hover = c;
            } else return x.fail(line, "a hover class here changes the background: 'hover:bg-<colour>'", .{});
            continue;
        }
        try one(x, &s, tok, who, line);
    }
    // `border border-gray-200` is one border, drawn once.
    if (s.border_color != null or s.border_theme != null or s.border_width != null) {
        if (s.border_theme) |expr| {
            try s.calls.append(a, try std.fmt.allocPrint(a, ".border({s})", .{expr}));
        } else {
            const c = s.border_color orelse 0xe5e7eb;
            try s.calls.append(a, try std.fmt.allocPrint(a, ".border(ui.Color.hex(0x{x:0>6}))", .{c}));
        }
        if (s.border_width) |w| try s.calls.append(a, try std.fmt.allocPrint(a, ".borderW({})", .{w}));
    }
    return s;
}

fn one(x: *diag.Ctx, s: *Style, tok: []const u8, who: Who, line: u32) diag.Error!void {
    const a = x.a;
    if (who == .text and (std.mem.startsWith(u8, tok, "bg-") or eq(tok, "border") or std.mem.startsWith(u8, tok, "border-") or eq(tok, "shadow") or eq(tok, "shadow-sm") or eq(tok, "shadow-md") or eq(tok, "shadow-lg"))) {
        return x.fail(line, "'{s}' on a <Text>: a text has no box, so put it in a <View>", .{tok});
    }
    // Direction, spacing, alignment.
    if (eq(tok, "flex") or eq(tok, "row") or eq(tok, "flex-row")) return add(s, a, ".row()");
    if (eq(tok, "col") or eq(tok, "column") or eq(tok, "flex-col")) return add(s, a, ".column()");
    if (eq(tok, "items-center")) return add(s, a, ".itemsCenter()");
    if (eq(tok, "items-start")) return add(s, a, ".itemsStart()");
    if (eq(tok, "items-end")) return add(s, a, ".itemsEnd()");
    if (eq(tok, "items-stretch")) return add(s, a, ".itemsStretch()");
    if (eq(tok, "justify-center")) return add(s, a, ".justifyCenter()");
    if (eq(tok, "justify-end")) return add(s, a, ".justifyEnd()");
    if (eq(tok, "justify-between")) return add(s, a, ".justifyBetween()");
    if (eq(tok, "center")) return add(s, a, ".center()");
    if (eq(tok, "grow") or eq(tok, "flex-1")) return add(s, a, ".grow()");
    if (eq(tok, "absolute")) return add(s, a, ".absolute()");
    // Overflow and scrolling: nanoui scrolls vertically ().
    if (eq(tok, "overflow-hidden") or eq(tok, "overflow-y-hidden")) return add(s, a, ".clip()");
    if (eq(tok, "overflow-y-auto") or eq(tok, "overflow-y-scroll") or eq(tok, "overflow-auto") or eq(tok, "overflow-scroll") or eq(tok, "scroll") or eq(tok, "overflow-y")) return add(s, a, ".scrollY()");
    if (std.mem.startsWith(u8, tok, "gap-")) return px(s, a, ".gap(", tok["gap-".len..], line, x);
    if (std.mem.startsWith(u8, tok, "p-")) return px(s, a, ".p(", tok[2..], line, x);
    if (std.mem.startsWith(u8, tok, "px-")) return px(s, a, ".px(", tok[3..], line, x);
    if (std.mem.startsWith(u8, tok, "py-")) return px(s, a, ".py(", tok[3..], line, x);
    if (std.mem.startsWith(u8, tok, "pt-")) return px(s, a, ".pt(", tok[3..], line, x);
    if (std.mem.startsWith(u8, tok, "pb-")) return px(s, a, ".pb(", tok[3..], line, x);
    if (std.mem.startsWith(u8, tok, "pl-")) return px(s, a, ".pl(", tok[3..], line, x);
    if (std.mem.startsWith(u8, tok, "pr-")) return px(s, a, ".pr(", tok[3..], line, x);
    // Size.
    if (eq(tok, "w-full")) return add(s, a, ".wFull()");
    if (eq(tok, "h-full")) return add(s, a, ".hFull()");
    if (eq(tok, "size-full")) return add(s, a, ".sizeFull()");
    if (std.mem.startsWith(u8, tok, "min-w-")) return px(s, a, ".minW(", tok["min-w-".len..], line, x);
    if (std.mem.startsWith(u8, tok, "max-w-")) return px(s, a, ".maxW(", tok["max-w-".len..], line, x);
    if (std.mem.startsWith(u8, tok, "max-h-")) return px(s, a, ".maxH(", tok["max-h-".len..], line, x);
    if (std.mem.startsWith(u8, tok, "w-")) return px(s, a, ".w(", tok[2..], line, x);
    if (std.mem.startsWith(u8, tok, "h-")) return px(s, a, ".h(", tok[2..], line, x);
    // Borders and fills.
    if (eq(tok, "rounded")) return add(s, a, ".rounded(6)");
    if (eq(tok, "rounded-sm")) return add(s, a, ".rounded(4)");
    if (eq(tok, "rounded-md")) return add(s, a, ".rounded(8)");
    if (eq(tok, "rounded-lg")) return add(s, a, ".rounded(12)");
    if (eq(tok, "rounded-xl")) return add(s, a, ".rounded(16)");
    if (eq(tok, "rounded-full")) return add(s, a, ".roundedFull()");
    if (eq(tok, "border-dashed")) return add(s, a, ".dashed()");
    if (eq(tok, "border")) {
        if (s.border_color == null) s.border_color = 0xe5e7eb;
        return;
    }
    if (std.mem.startsWith(u8, tok, "border-")) {
        const rest = tok["border-".len..];
        if (std.fmt.parseFloat(f32, rest)) |w| {
            s.border_width = w;
            return;
        } else |_| {}
        if (rest.len == 1 and std.mem.indexOfScalar(u8, "btlrxy", rest[0]) != null) {
            return x.fail(line, "'{s}': nanoui draws a border on all four sides", .{tok});
        }
        if (themeColor(rest)) |expr| {
            s.border_theme = expr;
            return;
        }
        s.border_color = color(rest) orelse return x.fail(line, "'{s}': no such colour in the subset", .{tok});
        return;
    }
    if (std.mem.startsWith(u8, tok, "bg-")) {
        const rest = tok[3..];
        if (themeColor(rest)) |expr| return add(s, a, try std.fmt.allocPrint(a, ".bg({s})", .{expr}));
        return colorCall(x, s, ".bg(", rest, tok, line);
    }
    if (eq(tok, "shadow") or eq(tok, "shadow-sm")) return add(s, a, ".shadowSm()");
    if (eq(tok, "shadow-md")) return add(s, a, ".shadowMd()");
    if (eq(tok, "shadow-lg")) return add(s, a, ".shadowLg()");
    if (std.mem.startsWith(u8, tok, "opacity-")) return pct(s, a, ".opacity(", tok["opacity-".len..], line, x);
    // Text.
    if (std.mem.startsWith(u8, tok, "text-")) {
        const rest = tok["text-".len..];
        if (themeColor(rest)) |expr| {
            s.text.theme_color = expr;
            return;
        }
        return textToken(x, s, rest, line);
    }
    if (std.mem.startsWith(u8, tok, "font-")) return weightToken(x, s, tok["font-".len..], line);
    if (eq(tok, "mono")) {
        s.text.mono = true;
        return;
    }
    if (eq(tok, "truncate")) {
        s.text.truncate = true;
        return;
    }
    if (eq(tok, "wrap")) {
        s.text.wrap = true;
        return;
    }
    if (eq(tok, "tabular")) {
        s.text.tabular = true;
        return;
    }
    if (std.mem.startsWith(u8, tok, "m-") or std.mem.startsWith(u8, tok, "mt-") or std.mem.startsWith(u8, tok, "mb-") or std.mem.startsWith(u8, tok, "ml-") or std.mem.startsWith(u8, tok, "mr-") or std.mem.startsWith(u8, tok, "mx-") or std.mem.startsWith(u8, tok, "my-")) {
        return x.fail(line, "nanoui has no margins ('{s}'): space with 'gap-' or 'p-'", .{tok});
    }
    return x.fail(line, "'{s}' is not in the class subset", .{tok});
}

fn textToken(x: *diag.Ctx, s: *Style, rest: []const u8, line: u32) diag.Error!void {
    if (size(rest)) |v| {
        s.text.size = v;
        return;
    }
    if (color(rest)) |c| {
        s.text.color = c;
        return;
    }
    return x.fail(line, "'text-{s}' is neither a size (xs…3xl) nor a colour", .{rest});
}

fn weightToken(x: *diag.Ctx, s: *Style, rest: []const u8, line: u32) diag.Error!void {
    if (eq(rest, "mono")) {
        s.text.mono = true;
        return;
    }
    const w: ?[]const u8 = if (eq(rest, "thin")) ".thin" else if (eq(rest, "extralight")) ".extralight" else if (eq(rest, "light")) ".light" else if (eq(rest, "normal")) ".regular" else if (eq(rest, "medium")) ".medium" else if (eq(rest, "semibold")) ".semibold" else if (eq(rest, "bold")) ".bold" else if (eq(rest, "extrabold")) ".extrabold" else if (eq(rest, "black")) ".black" else null;
    if (w) |weight| {
        s.text.weight = weight;
        return;
    }
    return x.fail(line, "'font-{s}' is not a weight here", .{rest});
}

fn add(s: *Style, a: std.mem.Allocator, call: []const u8) diag.Error!void {
    try s.calls.append(a, call);
}

fn px(s: *Style, a: std.mem.Allocator, prefix: []const u8, num: []const u8, line: u32, x: *diag.Ctx) diag.Error!void {
    const v = spacing(num) orelse return x.fail(line, "'{s}{s}' is not a spacing step", .{ prefix, num });
    try s.calls.append(a, try std.fmt.allocPrint(a, "{s}{})", .{ prefix, v }));
}

fn pct(s: *Style, a: std.mem.Allocator, prefix: []const u8, num: []const u8, line: u32, x: *diag.Ctx) diag.Error!void {
    const n = std.fmt.parseInt(u16, num, 10) catch return x.fail(line, "'{s}{s}' is not an opacity", .{ prefix, num });
    const v: f32 = @as(f32, @floatFromInt(n)) / 100;
    try s.calls.append(a, try std.fmt.allocPrint(a, "{s}{})", .{ prefix, v }));
}

fn colorCall(x: *diag.Ctx, s: *Style, prefix: []const u8, name: []const u8, token: []const u8, line: u32) diag.Error!void {
    const c = color(name) orelse return x.fail(line, "'{s}': no such colour in the subset", .{token});
    try s.calls.append(x.a, try std.fmt.allocPrint(x.a, "{s}ui.Color.hex(0x{x:0>6}))", .{ prefix, c }));
}

/// Tailwind's spacing scale: 1 is 4 points.
pub fn spacing(num: []const u8) ?f32 {
    const v = std.fmt.parseFloat(f32, num) catch return null;
    return v * 4;
}

pub fn size(name: []const u8) ?f32 {
    const Entry = struct { name: []const u8, value: f32 };
    const table = [_]Entry{
        .{ .name = "xs", .value = 12 },   .{ .name = "sm", .value = 14 },
        .{ .name = "base", .value = 16 }, .{ .name = "lg", .value = 18 },
        .{ .name = "xl", .value = 20 },   .{ .name = "2xl", .value = 24 },
        .{ .name = "3xl", .value = 30 },  .{ .name = "4xl", .value = 36 },
    };
    for (table) |row| if (eq(name, row.name)) return row.value;
    return null;
}

pub fn color(name: []const u8) ?u32 {
    const Entry = struct { name: []const u8, value: u32 };
    const table = [_]Entry{
        .{ .name = "white", .value = 0xffffff },      .{ .name = "black", .value = 0x000000 },
        .{ .name = "gray-50", .value = 0xf9fafb },    .{ .name = "gray-100", .value = 0xf3f4f6 },
        .{ .name = "gray-200", .value = 0xe5e7eb },   .{ .name = "gray-300", .value = 0xd1d5db },
        .{ .name = "gray-400", .value = 0x9ca3af },   .{ .name = "gray-500", .value = 0x6b7280 },
        .{ .name = "gray-600", .value = 0x4b5563 },   .{ .name = "gray-700", .value = 0x374151 },
        .{ .name = "gray-800", .value = 0x1f2937 },   .{ .name = "gray-900", .value = 0x111827 },
        .{ .name = "zinc-100", .value = 0xf4f4f5 },   .{ .name = "zinc-800", .value = 0x27272a },
        .{ .name = "blue-100", .value = 0xdbeafe },   .{ .name = "blue-500", .value = 0x3b82f6 },
        .{ .name = "blue-600", .value = 0x2563eb },   .{ .name = "blue-700", .value = 0x1d4ed8 },
        .{ .name = "indigo-600", .value = 0x4f46e5 }, .{ .name = "red-500", .value = 0xef4444 },
        .{ .name = "red-600", .value = 0xdc2626 },    .{ .name = "green-500", .value = 0x22c55e },
        .{ .name = "green-600", .value = 0x16a34a },  .{ .name = "emerald-600", .value = 0x059669 },
        .{ .name = "amber-500", .value = 0xf59e0b },  .{ .name = "amber-600", .value = 0xd97706 },
    };
    for (table) |row| if (eq(name, row.name)) return row.value;
    return null;
}

fn themeColor(name: []const u8) ?[]const u8 {
    // Box backgrounds.
    if (std.mem.eql(u8, name, "background")) return "c.theme.background";
    if (std.mem.eql(u8, name, "surface")) return "c.theme.surface";
    if (std.mem.eql(u8, name, "surface-hover")) return "c.theme.surface_hover";
    if (std.mem.eql(u8, name, "primary") or std.mem.eql(u8, name, "accent")) return "c.theme.accent";
    if (std.mem.eql(u8, name, "primary-hover") or std.mem.eql(u8, name, "accent-hover")) return "c.theme.accent_hover";
    if (std.mem.eql(u8, name, "primary-foreground") or std.mem.eql(u8, name, "accent-foreground") or std.mem.eql(u8, name, "accent-text")) return "c.theme.accent_text";
    if (std.mem.eql(u8, name, "danger")) return "c.theme.danger";
    if (std.mem.eql(u8, name, "success")) return "c.theme.success";
    if (std.mem.eql(u8, name, "track")) return "c.theme.track";
    if (std.mem.eql(u8, name, "knob")) return "c.theme.knob";
    if (std.mem.eql(u8, name, "muted")) return "c.theme.muted";
    // Text colours.
    if (std.mem.eql(u8, name, "foreground") or std.mem.eql(u8, name, "text")) return "c.theme.text";
    if (std.mem.eql(u8, name, "muted-foreground")) return "c.theme.muted";
    // Borders.
    if (std.mem.eql(u8, name, "border")) return "c.theme.border";
    return null;
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}
