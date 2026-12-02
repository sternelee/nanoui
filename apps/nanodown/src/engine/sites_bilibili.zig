//! Bilibili: the watch page's `__playinfo__` blob when it carries DASH
//! URLs, otherwise the `view` + `playurl` pair, whose `dash.video` and
//! `dash.audio` lists are merged into one file by the job.
const std = @import("std");
const media = @import("../model/media.zig");
const pg = @import("page.zig");
const extract = @import("extract.zig");

const fetch = extract.fetch;
const labelFor = extract.labelFor;
const sites = @import("sites.zig");
const pairBestAudio = sites.pairBestAudio;

pub fn bilibili(gpa: std.mem.Allocator, url: []const u8, body: []const u8, out: *std.ArrayList(media.Format)) !void {
    var owned_json: ?[]u8 = null;
    defer if (owned_json) |j| gpa.free(j);
    const json = blk: {
        if (std.mem.indexOf(u8, body, "__playinfo__")) |at| {
            if (std.mem.indexOfScalarPos(u8, body, at, '{')) |brace| {
                if (pg.sliceObject(body, brace)) |j| break :blk j;
            }
        }
        if (bilibiliApi(gpa, url)) |j| {
            owned_json = j;
            break :blk j;
        }
        return;
    };

    // `dash.video[]` and `dash.audio[]`.
    for ([_]struct { key: []const u8, kind: media.Format.Kind }{
        .{ .key = "\"video\":[", .kind = .video },
        .{ .key = "\"audio\":[", .kind = .audio },
    }) |want| {
        const list_at = std.mem.indexOf(u8, json, want.key) orelse continue;
        var i = list_at + want.key.len;
        var depth: usize = 1;
        const start = i;
        while (i < json.len and depth > 0) : (i += 1) {
            switch (json[i]) {
                '[' => depth += 1,
                ']' => depth -= 1,
                else => {},
            }
        }
        var objects = std.mem.splitSequence(u8, json[start..i], "},{");
        while (objects.next()) |obj| {
            const raw_direct = pg.findJson(obj, "baseUrl") orelse pg.findJson(obj, "base_url") orelse continue;
            const direct = try pg.unescape(gpa, raw_direct);
            var f: media.Format = .{
                .id = try gpa.dupe(u8, pg.findJson(obj, "id") orelse "0"),
                .url = direct,
                .ext = try gpa.dupe(u8, if (want.kind == .video) "mp4" else "m4a"),
                .kind = want.kind,
                .codec = try gpa.dupe(u8, pg.findJson(obj, "codecs") orelse ""),
            };
            if (pg.findJson(obj, "bandwidth")) |b| f.bitrate = std.fmt.parseInt(u32, b, 10) catch 0;
            if (pg.findJson(obj, "width")) |w| f.width = std.fmt.parseInt(u32, w, 10) catch 0;
            if (pg.findJson(obj, "height")) |h| f.height = std.fmt.parseInt(u32, h, 10) catch 0;
            f.label = try labelFor(gpa, f);
            try out.append(gpa, f);
        }
    }
    pairBestAudio(gpa, out);
    // `durl` is a progressive file, split into parts; fallback to fnval=1 when DASH is absent.
    if (out.items.len == 0) {
        if (std.mem.indexOf(u8, json, "\"durl\":[")) |d| {
            var i = d;
            while (std.mem.indexOfPos(u8, json, i, "\"url\":\"")) |u_at| {
                const from = u_at + 7;
                const close = std.mem.indexOfScalarPos(u8, json, from, '"') orelse break;
                try out.append(gpa, .{
                    .id = try gpa.dupe(u8, "0"),
                    .label = try gpa.dupe(u8, "Original"),
                    .ext = try gpa.dupe(u8, "mp4"),
                    .url = try pg.unescape(gpa, json[from..close]),
                    .kind = .video,
                });
                i = close;
            }
        }
    }
}

/// Gives every H.264/MP4 video format the best audio track so `job.run` muxes them.
/// Wait: `formats` also keeps standalone audio entries for "Download as Audio".
/// Note: in `bilibili` JSON, `mimeType` / `codecs` sits inside each object.
// Note: Bilibili `fnval=16` is DASH fMP4 (`avc1`/`hev1`/`av01`).
// Also ensure `youtube` `readFormat` reads `codecs` even when `mimeType` has `"video/mp4; codecs=\"avc1.640028\""`.

fn bilibiliApi(gpa: std.mem.Allocator, url: []const u8) ?[]u8 {
    const bvid = bilibiliBv(url) orelse return null;
    var view_buf: [160]u8 = undefined;
    const view_url = std.fmt.bufPrint(&view_buf, "https://api.bilibili.com/x/web-interface/view?bvid={s}", .{bvid}) catch return null;
    var vr = fetch(gpa, view_url, url);
    defer vr.deinit();
    if (vr.status() != 200) return null;
    const cid = pg.findJson(vr.body(), "cid") orelse return null;
    var play_buf: [256]u8 = undefined;
    const play_url = std.fmt.bufPrint(&play_buf, "https://api.bilibili.com/x/player/playurl?bvid={s}&cid={s}&qn=80&fnval=16", .{ bvid, cid }) catch return null;
    var pr = fetch(gpa, play_url, url);
    defer pr.deinit();
    if (pr.status() != 200 or pr.body().len == 0) return null;
    return gpa.dupe(u8, pr.body()) catch null;
}

fn bilibiliBv(url: []const u8) ?[]const u8 {
    const at = std.mem.indexOf(u8, url, "BV") orelse return null;
    const rest = url[at..];
    var end: usize = 0;
    while (end < rest.len and std.ascii.isAlphanumeric(rest[end])) : (end += 1) {}
    return if (end >= 12) rest[0..end] else null;
}
