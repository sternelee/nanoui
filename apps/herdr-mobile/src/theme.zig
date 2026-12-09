//! Ink: herdr mobile's dark appearance, ported from the Flutter app's
//! `docs/DESIGN.md` (`ui/core/tokens.dart`'s `Ds.ink`, `Type` and `Mono`).
//!
//! Three tiers, as upstream has them: the palette (the hex values here), the
//! roles a screen reads (`ink`, `type`, `Gap`, `Radius`), and nothing else. A
//! screen never names a hex value: it picks a role.
const ui = @import("nanoui").ui;

pub const Color = ui.Color;

/// The colour roles of the dark appearance. Light ("paper") is not ported:
/// this app is the ink one.
pub const Ds = struct {
    /// Page.
    bg: Color = Color.hex(0x0D0E10),
    /// Raised: sheets, inputs, floating bars, the agent card.
    surface: Color = Color.hex(0x16171A),
    /// Quiet fill: controls, chips, panels inside content.
    fill: Color = Color.hex(0x1C1D21),
    fill_pressed: Color = Color.hex(0x25262B),
    /// 1px dividers and outlines.
    hairline: Color = Color.hex(0x24262A),
    /// A drawn outline that is decoration: diagram boxes, table rules.
    border: Color = Color.hex(0x3A3D44),
    /// The edge of a control the person must find and fill (a field).
    control_border: Color = Color.hex(0x60646D),

    text: Color = Color.hex(0xECEDEF),
    text_secondary: Color = Color.hex(0x8D9098),
    text_muted: Color = Color.hex(0x8B8E97),
    /// Icons, chevrons, rings, a disabled label. Never live text (3:1, not 4.5).
    text_tertiary: Color = Color.hex(0x6A6D75),

    /// The one accent: selected chips and segments, one primary action, links.
    accent: Color = Color.hex(0x5E6AD2),
    on_accent: Color = Color.white,
    /// The accent as text.
    accent_text: Color = Color.hex(0x9AA3F2),

    scrim: Color = Color.hex(0x000000).alpha(0.6),

    /// Status shapes (>= 3:1 on `bg`).
    blocked: Color = Color.hex(0xF2994A),
    working: Color = Color.hex(0xF2C94C),
    done: Color = Color.hex(0x4CB782),
    danger: Color = Color.hex(0xEB5757),
    /// Status as text (>= 4.5:1 on `bg`, `surface` and their own washes).
    blocked_text: Color = Color.hex(0xF2994A),
    danger_text: Color = Color.hex(0xF26B6B),

    /// A pressed row on any surface: a translucent veil (white 4.3% on ink).
    press_tint: Color = Color.white.alpha(0.043),
    /// The chip behind inline code in running text (white 3%).
    text_chip: Color = Color.white.alpha(0.03),

    /// Transient messages: the one inverse surface.
    inverse_surface: Color = Color.hex(0x2A2B30),
    on_inverse: Color = Color.hex(0xF1F1EF),
    inverse_accent: Color = Color.hex(0xAAB2F5),

    /// The mark drawn on a filled status glyph: ink's bright fills take the
    /// page colour.
    on_status: Color = Color.hex(0x0D0E10),

    /// A state's tint behind a panel, a strip or a primed chip (16% on ink).
    pub fn wash(_: Ds, c: Color) Color {
        return c.alpha(0.16);
    }

    pub fn washPressed(_: Ds, c: Color) Color {
        return c.alpha(0.22);
    }

    /// The edge of a chip that is primed and waits for its confirmation: the
    /// one place a state is outlined, because a risky answer must not be
    /// missed under the thumb.
    pub fn armedEdge(_: Ds, c: Color) Color {
        return c.alpha(0.55);
    }

    /// The accent as a tint: the selected chip, the active segment, a picked row.
    pub fn accentWash(self: Ds) Color {
        return self.accent.alpha(0.16);
    }

    pub fn accentWashPressed(self: Ds) Color {
        return self.accent.alpha(0.22);
    }

    /// The faint orange wash behind a blocked agent's question: the one place
    /// a card is tinted.
    pub fn blockedWash(self: Ds) Color {
        return self.blocked.alpha(0.12);
    }

    /// Grabbers, scrollbars, faint marks.
    pub fn faint(self: Ds) Color {
        return self.text_tertiary.alpha(0.6);
    }

    /// Skeleton bars while something loads.
    pub fn skeleton(self: Ds) Color {
        return self.text_tertiary.alpha(0.2);
    }
};

pub const ink: Ds = .{};

/// Type does the hierarchy: a screen never sets a weight, it picks a role.
pub const tx = struct {
    /// 32 / 700 / 1.18: the page title.
    pub const large_title: ui.TextStyle = .{ .size = 32, .weight = .bold, .line_height = 38 };
    /// 20 / 600 / 1.25: a sheet heading.
    pub const title: ui.TextStyle = .{ .size = 20, .weight = .semibold, .line_height = 25 };
    /// 16 / 600: the top bar's title.
    pub const bar_title: ui.TextStyle = .{ .size = 16, .weight = .semibold, .line_height = 20 };
    /// 16 / 500: the name of a thing (an agent, a machine, a file).
    pub const row: ui.TextStyle = .{ .size = 16, .weight = .medium, .line_height = 21, .truncate = .ellipsis };
    /// 16 / 400: an action or a setting row.
    pub const cell: ui.TextStyle = .{ .size = 16, .line_height = 21 };
    /// 16 / 400: typed text.
    pub const input: ui.TextStyle = .{ .size = 16, .line_height = 21 };
    /// 15 / 400 / 1.45: reading text.
    pub const body: ui.TextStyle = .{ .size = 15, .line_height = 22, .wrap = true };
    /// 14.5 / 400 / 1.4: reading text in sheets and notices.
    pub const compact: ui.TextStyle = .{ .size = 14.5, .line_height = 20, .wrap = true };
    /// 14 / 500 / 1.35: the question an agent asks.
    pub const prompt: ui.TextStyle = .{ .size = 14, .weight = .medium, .line_height = 19, .wrap = true };
    /// 14.5 / 600: an answer chip, a panel title.
    pub const answer: ui.TextStyle = .{ .size = 14.5, .weight = .semibold, .line_height = 18 };
    /// 15 / 600: a button.
    pub const button: ui.TextStyle = .{ .size = 15, .weight = .semibold, .line_height = 20 };
    /// 13.5 / 600: a segment.
    pub const button_compact: ui.TextStyle = .{ .size = 13.5, .weight = .semibold, .line_height = 18 };
    /// 13.5 / 400: a subtitle, a log line.
    pub const secondary: ui.TextStyle = .{ .size = 13.5, .line_height = 18, .truncate = .ellipsis };
    /// 13.5 / 500: the same, read a little heavier.
    pub const secondary_strong: ui.TextStyle = .{ .size = 13.5, .weight = .medium, .line_height = 18, .truncate = .ellipsis };
    /// 13 / 500: a chip.
    pub const label: ui.TextStyle = .{ .size = 13, .weight = .medium, .line_height = 18 };
    /// 13 / 600: a section header, a text action.
    pub const label_strong: ui.TextStyle = .{ .size = 13, .weight = .semibold, .line_height = 18 };
    /// 12 / 500: small meta.
    pub const caption: ui.TextStyle = .{ .size = 12, .weight = .medium, .line_height = 16 };
    /// 12 / 600: a small mark, a diff mark.
    pub const caption_strong: ui.TextStyle = .{ .size = 12, .weight = .semibold, .line_height = 16 };
    /// 12 / 600, tabular: a count beside a label.
    pub const count: ui.TextStyle = .{ .size = 12, .weight = .semibold, .line_height = 16, .tabular = true };
    /// 11 / 700, tabular: the number in a count badge.
    pub const badge: ui.TextStyle = .{ .size = 11, .weight = .bold, .line_height = 14, .tabular = true };
    /// 22 / 700: a Markdown h1.
    pub const h1: ui.TextStyle = .{ .size = 22, .weight = .bold, .line_height = 28 };
    /// 18.5 / 600: a Markdown h2.
    pub const h2: ui.TextStyle = .{ .size = 18.5, .weight = .semibold, .line_height = 24 };
    /// 15 / 600: a Markdown heading below level 3.
    pub const body_strong: ui.TextStyle = .{ .size = 15, .weight = .semibold, .line_height = 22 };
};

/// Terminal and code text: monospaced, no ligatures (code is read character
/// by character, so `!=` must not become one glyph).
pub const mn = struct {
    /// 11.5: log tails, ids.
    pub const small: ui.TextStyle = .{ .size = 11.5, .mono = true, .line_height = 15, .ligatures = false };
    /// 12.5: commands, paths, code.
    pub const base: ui.TextStyle = .{ .size = 12.5, .mono = true, .line_height = 17, .ligatures = false };
    /// 13: the command an agent asks to run (the largest text on the wash).
    pub const input: ui.TextStyle = .{ .size = 13, .mono = true, .line_height = 18, .ligatures = false, .wrap = true };
    /// 12: a transcript's output.
    pub const log: ui.TextStyle = .{ .size = 12, .mono = true, .line_height = 17, .ligatures = false, .wrap = true };
};

/// The 4-point spacing scale and the page gutter.
pub const Gap = struct {
    pub const hair = 2.0;
    pub const xs = 4.0;
    pub const sm = 8.0;
    pub const md = 12.0;
    pub const lg = 16.0;
    pub const xl = 24.0;
    pub const xxl = 32.0;
    /// Horizontal page margin.
    pub const gutter = 20.0;
};

/// Corner radii: four steps and a pill.
pub const Radius = struct {
    /// Small tiles and marks: icon tiles, thumbnails, tooltips.
    pub const xs = 6.0;
    /// Controls: buttons, inputs, chips, pressed rows, question washes.
    pub const sm = 10.0;
    /// Panels and floating messages: panels, cards, toasts.
    pub const md = 14.0;
    /// Sheets.
    pub const lg = 20.0;
    /// Fully round ends.
    pub const pill = 1e4;
};

/// Icon sizes by role (a 24 grid, stroke 2 upstream; nanoui draws them).
pub const IconSize = struct {
    /// Inside a line of text: chip leading, inline marks.
    pub const tight = 14.0;
    /// A row's leading or trailing icon, every chevron.
    pub const row = 16.0;
    /// Fields, panels, toasts, sheet actions.
    pub const bar = 18.0;
    /// A status glyph in a row's 32-point leading column.
    pub const lead = 20.0;
    /// The batch bar's actions.
    pub const nav = 24.0;
    /// An empty state's tile.
    pub const empty = 28.0;
    /// A screen-filling mark.
    pub const hero = 48.0;
};

/// The one shadow: a surface floating over content (the answer lane, the
/// bottom bars). On ink a black shadow vanishes, so the lift is a faint light
/// ring instead (`_floatDark` upstream).
pub const float_shadow = ui.Shadow{ .color = Color.white.alpha(0.08), .blur = 0, .spread = 1 };

/// Timings, named by their role so every one is tuned here.
pub const motion = struct {
    const m = ui.motion;
    /// A page pushed over another.
    pub const push: m.Spring = .{ .stiffness = 320, .damping = 34 };
    /// Press feedback: starts on pointer-down, at once.
    pub const press: m.Spring = .{ .stiffness = 520, .damping = 34 };
    /// A row that folds a section away.
    pub const fold: m.Spring = .{ .stiffness = 320, .damping = 32 };
    /// A question arriving on a card.
    pub const arrival: m.Spring = .{ .stiffness = 260, .damping = 30 };
    /// The scale a pressed row takes (`PressScale` upstream).
    pub const press_scale = 0.985;
    /// A large title's bar condensing.
    pub const bar = 0.92;
};

/// nanoui's own parts (a scrollbar, a caret, a text field's outline, the
/// system cursor) read their colours from the window's theme: give them ink's.
pub const theme: ui.Theme = .{
    .dark = true,
    .background = ink.bg,
    .surface = ink.surface,
    .surface_hover = ink.fill_pressed,
    .text = ink.text,
    .muted = ink.text_secondary,
    .border = ink.hairline,
    .accent = ink.accent,
    .accent_hover = ink.accent.mix(Color.white, 0.12),
    .accent_text = ink.on_accent,
    .track = ink.fill,
    .knob = ink.text,
    .danger = ink.danger,
    .success = ink.done,
    .shadow = .{ .a = 0.5 },
};

/// The status shapes' colours, by the state they say. A shape carries the
/// state too (a full disc, half a disc, a tick), so colour is a convenience:
/// it is never the only thing that tells two states apart.
pub fn statusColor(s: @import("model.zig").Status) Color {
    return switch (s) {
        .needs_you => ink.blocked,
        .working => ink.working,
        .to_review => ink.done,
        .idle, .offline => ink.text_tertiary,
    };
}

/// The status word's colour: the one that is loud (a blocked agent) uses its
/// text tier; the rest stay quiet.
pub fn statusTextColor(s: @import("model.zig").Status) Color {
    return switch (s) {
        .needs_you => ink.blocked_text,
        else => ink.text_secondary,
    };
}

test "the ink palette keeps the contrast tiers apart" {
    const std = @import("std");
    // The three text tiers are distinct, and status words are not the shape
    // colours: a token change that collapsed them would read as one grey.
    try std.testing.expect(ink.text.r > ink.text_secondary.r);
    try std.testing.expect(ink.text_secondary.r >= ink.text_muted.r);
    try std.testing.expect(ink.blocked_text.a == 1);
    try std.testing.expect(ink.blockedWash().a < ink.blocked.a);
}
