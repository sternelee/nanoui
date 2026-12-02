//! What every site reader needs: an environment credential, a one-file video
//! appended to the list, and the small URL helpers the readers share.
const std = @import("std");
const media = @import("../model/media.zig");
const extract = @import("extract.zig");

const labelFor = extract.labelFor;

/// An environment variable's value, or `fallback` when unset. Reads at call
/// time so a credential can be supplied without rebuilding.
pub fn envOr(name: [:0]const u8, fallback: []const u8) []const u8 {
    if (std.c.getenv(name)) |v| {
        const s = std.mem.span(v);
        if (s.len > 0) return s;
    }
    return fallback;
}

/// Appends a single-file video, freeing nothing the caller owns.
pub fn addVideo(gpa: std.mem.Allocator, out: *std.ArrayList(media.Format), url: []const u8, height: u32) !void {
    var f: media.Format = .{
        .id = try gpa.dupe(u8, "0"),
        .ext = try gpa.dupe(u8, "mp4"),
        .url = try gpa.dupe(u8, url),
        .height = height,
        .kind = .video,
    };
    f.label = try labelFor(gpa, f);
    try out.append(gpa, f);
}

pub fn segmentAt(s: []const u8) ?[]const u8 {
    const end = std.mem.indexOfAny(u8, s, "/?#") orelse s.len;
    return if (end > 0) s[0..end] else null;
}

pub fn lastSegment(url: []const u8) ?[]const u8 {
    const no_q = if (std.mem.indexOfAny(u8, url, "?#")) |q| url[0..q] else url;
    const trimmed = std.mem.trimEnd(u8, no_q, "/");
    const slash = std.mem.lastIndexOfScalar(u8, trimmed, '/') orelse return null;
    const seg = trimmed[slash + 1 ..];
    return if (seg.len > 0) seg else null;
}

pub fn twitchLogin(url: []const u8) ?[]const u8 {
    const at = std.mem.indexOf(u8, url, "twitch.tv/") orelse return null;
    const rest = url[at + "twitch.tv/".len ..];
    const seg = segmentAt(rest) orelse return null;
    if (std.mem.eql(u8, seg, "videos") or std.mem.eql(u8, seg, "directory")) return null;
    return seg;
}

pub fn kickChannel(url: []const u8) ?[]const u8 {
    const at = std.mem.indexOf(u8, url, "kick.com/") orelse return null;
    return segmentAt(url[at + "kick.com/".len ..]);
}

pub fn urlEncode(gpa: std.mem.Allocator, s: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    for (s) |ch| {
        if (std.ascii.isAlphanumeric(ch) or ch == '-' or ch == '_' or ch == '.' or ch == '~') {
            try out.append(gpa, ch);
        } else {
            try out.print(gpa, "%{X:0>2}", .{ch});
        }
    }
    return out.toOwnedSlice(gpa);
}
