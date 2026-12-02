//! Video services read through their own public API: PeerTube, Dailymotion,
//! Streamable, and Twitch's and Kick's GraphQL/Usher pair.
const std = @import("std");
const nanoui = @import("nanoui");
const media = @import("../model/media.zig");
const http = @import("http.zig");
const pg = @import("page.zig");
const extract = @import("extract.zig");

const httpz = http;
const fetch = extract.fetch;
const labelFor = extract.labelFor;
const shared = @import("sites_shared.zig");
const addVideo = shared.addVideo;
const envOr = shared.envOr;
const urlEncode = shared.urlEncode;
const segmentAt = shared.segmentAt;
const lastSegment = shared.lastSegment;
const kickChannel = shared.kickChannel;
const twitchLogin = shared.twitchLogin;
const sites = @import("sites.zig");

/// PeerTube: any instance exposes `/api/v1/videos/<uuid>` for `/w/<id>` or
/// `/videos/watch/<id>`. Gives clean HLS and MP4 files.
pub fn peertube(gpa: std.mem.Allocator, url: []const u8, body: []const u8, out: *std.ArrayList(media.Format)) !void {
    _ = body;
    const vid = peertubeId(url) orelse return;
    const scheme_end = std.mem.indexOf(u8, url, "://") orelse return;
    const host_end = std.mem.indexOfScalarPos(u8, url, scheme_end + 3, '/') orelse url.len;
    const origin = url[0..host_end];
    const api = try std.fmt.allocPrint(gpa, "{s}/api/v1/videos/{s}", .{ origin, vid });
    defer gpa.free(api);
    var r = fetch(gpa, api, url);
    defer r.deinit();
    if (r.status() != 200) return;
    if (pg.findJson(r.body(), "playlistUrl")) |raw| {
        const u = try pg.unescape(gpa, raw);
        if (std.mem.startsWith(u8, u, "http")) {
            try out.append(gpa, .{
                .id = try gpa.dupe(u8, "hls"),
                .label = try gpa.dupe(u8, "Auto"),
                .ext = try gpa.dupe(u8, "mp4"),
                .manifest = .{ .hls = u },
                .kind = .video,
            });
            return;
        }
        gpa.free(u);
    }
    if (pg.findJson(r.body(), "fileDownloadUrl")) |raw| {
        const u = try pg.unescape(gpa, raw);
        if (std.mem.startsWith(u8, u, "http")) {
            try out.append(gpa, .{
                .id = try gpa.dupe(u8, "0"),
                .label = try gpa.dupe(u8, "Original"),
                .ext = try gpa.dupe(u8, "mp4"),
                .url = u,
                .kind = .video,
            });
        } else gpa.free(u);
    }
}

fn peertubeId(url: []const u8) ?[]const u8 {
    for ([_][]const u8{ "/w/", "/videos/watch/", "/videos/embed/" }) |pat| {
        if (std.mem.indexOf(u8, url, pat)) |at| {
            const rest = url[at + pat.len ..];
            const end = std.mem.indexOfAny(u8, rest, "/?#") orelse rest.len;
            if (end > 0) return rest[0..end];
        }
    }
    return null;
}

/// Streamable: `api.streamable.com/videos/<code>` returns clean MP4 files.
pub fn streamable(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    const code = streamableId(url) orelse return;
    var u_buf: [160]u8 = undefined;
    const api = std.fmt.bufPrint(&u_buf, "https://api.streamable.com/videos/{s}", .{code}) catch return;
    var r = fetch(gpa, api, url);
    defer r.deinit();
    if (r.status() != 200) return;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, r.body(), i, "\"url\":\"http")) |at| {
        const from = at + 7;
        const close = std.mem.indexOfScalarPos(u8, r.body(), from, '"') orelse break;
        i = close;
        const raw = r.body()[from..close];
        if (std.mem.indexOf(u8, raw, ".mp4") == null) continue;
        const u = try pg.unescape(gpa, raw);
        errdefer gpa.free(u);
        const h_ctx = r.body()[if (at > 200) at - 200 else 0 .. at];
        const h: u32 = if (pg.findJson(h_ctx, "height")) |hv| std.fmt.parseInt(u32, hv, 10) catch 0 else 0;
        var f: media.Format = .{
            .id = try std.fmt.allocPrint(gpa, "{d}", .{out.items.len}),
            .ext = try gpa.dupe(u8, "mp4"),
            .url = u,
            .height = h,
            .kind = .video,
        };
        f.label = try labelFor(gpa, f);
        try out.append(gpa, f);
    }
}

fn streamableId(url: []const u8) ?[]const u8 {
    const at = std.mem.indexOf(u8, url, "streamable.com/") orelse return null;
    var rest = url[at + "streamable.com/".len ..];
    if (std.mem.startsWith(u8, rest, "e/")) rest = rest[2..];
    if (std.mem.startsWith(u8, rest, "m/")) rest = rest[2..];
    const end = std.mem.indexOfAny(u8, rest, "/?#") orelse rest.len;
    return if (end > 0) rest[0..end] else null;
}

/// Twitch: live streams, VODs (`/videos/<id>`), and clips via public GraphQL + Usher.
pub fn twitch(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    const cid = "kimne78kx3ncx6brgo4mv6wki5h1ko";
    const headers = [_]nanoui.http.Header{
        .{ .name = "Client-ID", .value = cid },
        .{ .name = "Content-Type", .value = "application/json" },
        httpz.user_agent,
    };
    if (std.mem.indexOf(u8, url, "/clip/") != null or std.mem.indexOf(u8, url, "clips.twitch.tv/") != null) {
        const slug = lastSegment(url) orelse return;
        const q = try std.fmt.allocPrint(
            gpa,
            "{{\"operationName\":\"VideoAccessToken_Clip\",\"variables\":{{\"slug\":\"{s}\"}},\"query\":\"query VideoAccessToken_Clip($slug: ID!) {{ clip(slug: $slug) {{ playbackAccessToken(params: {{platform: \\\"web\\\", playerBackend: \\\"mediaplayer\\\", playerType: \\\"site\\\"}}) {{ signature value }} videoQualities {{ quality sourceURL }} }} }}\"}}",
            .{slug},
        );
        defer gpa.free(q);
        var r = httpz.send(gpa, .{ .url = "https://gql.twitch.tv/gql", .method = "POST", .headers = &headers, .body = q, .timeout = 15 });
        defer r.deinit();
        if (r.status() != 200) return;
        const sig = pg.findJson(r.body(), "signature") orelse return;
        const val = pg.findJson(r.body(), "value") orelse return;
        const val_unesc = try pg.unescape(gpa, val);
        defer gpa.free(val_unesc);
        const enc_val = try urlEncode(gpa, val_unesc);
        defer gpa.free(enc_val);
        var i: usize = 0;
        while (std.mem.indexOfPos(u8, r.body(), i, "\"sourceURL\":\"")) |at| {
            const from = at + "\"sourceURL\":\"".len;
            const close = std.mem.indexOfScalarPos(u8, r.body(), from, '"') orelse break;
            i = close;
            const base = r.body()[from..close];
            const full = try std.fmt.allocPrint(gpa, "{s}?sig={s}&token={s}", .{ base, sig, enc_val });
            const h_ctx = r.body()[if (at > 80) at - 80 else 0 .. at];
            const h: u32 = if (pg.findJson(h_ctx, "quality")) |qv| std.fmt.parseInt(u32, qv, 10) catch 0 else 0;
            var f: media.Format = .{
                .id = try std.fmt.allocPrint(gpa, "{d}", .{out.items.len}),
                .ext = try gpa.dupe(u8, "mp4"),
                .url = full,
                .height = h,
                .kind = .video,
            };
            f.label = try labelFor(gpa, f);
            try out.append(gpa, f);
        }
        return;
    }

    const vod_id = if (std.mem.indexOf(u8, url, "/videos/")) |at| segmentAt(url[at + 8 ..]) else null;
    const login = if (vod_id == null) twitchLogin(url) else null;
    if (vod_id == null and login == null) return;

    const q = if (vod_id) |vid|
        try std.fmt.allocPrint(gpa, "{{\"variables\":{{\"vodID\":\"{s}\"}},\"query\":\"query($vodID: ID!) {{ videoPlaybackAccessToken(id: $vodID, params: {{platform: \\\"web\\\", playerBackend: \\\"mediaplayer\\\", playerType: \\\"site\\\"}}) {{ value signature }} }}\"}}", .{vid})
    else
        try std.fmt.allocPrint(gpa, "{{\"variables\":{{\"login\":\"{s}\"}},\"query\":\"query($login: String!) {{ streamPlaybackAccessToken(channelName: $login, params: {{platform: \\\"web\\\", playerBackend: \\\"mediaplayer\\\", playerType: \\\"site\\\"}}) {{ value signature }} }}\"}}", .{login.?});
    defer gpa.free(q);

    var r = httpz.send(gpa, .{ .url = "https://gql.twitch.tv/gql", .method = "POST", .headers = &headers, .body = q, .timeout = 15 });
    defer r.deinit();
    if (r.status() != 200) return;
    const sig = pg.findJson(r.body(), "signature") orelse return;
    const val = pg.findJson(r.body(), "value") orelse return;
    const val_unesc = try pg.unescape(gpa, val);
    defer gpa.free(val_unesc);
    const enc_val = try urlEncode(gpa, val_unesc);
    defer gpa.free(enc_val);

    const usher = if (vod_id) |vid|
        try std.fmt.allocPrint(gpa, "https://usher.ttvnw.net/vod/{s}.m3u8?allow_source=true&sig={s}&token={s}", .{ vid, sig, enc_val })
    else
        try std.fmt.allocPrint(gpa, "https://usher.ttvnw.net/api/channel/hls/{s}.m3u8?allow_source=true&sig={s}&token={s}", .{ login.?, sig, enc_val });
    try out.append(gpa, .{
        .id = try gpa.dupe(u8, "hls"),
        .label = try gpa.dupe(u8, if (vod_id != null) "Auto" else "Live"),
        .ext = try gpa.dupe(u8, "mp4"),
        .manifest = .{ .hls = usher },
        .kind = .video,
    });
}

/// Kick: live channels via `/api/v2/channels/<slug>` and VODs via `/api/v1/video/<uuid>`.
pub fn kick(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    if (std.mem.indexOf(u8, url, "/videos/") orelse std.mem.indexOf(u8, url, "/video/")) |_| {
        const uuid = lastSegment(url) orelse return;
        const api = try std.fmt.allocPrint(gpa, "https://kick.com/api/v1/video/{s}", .{uuid});
        defer gpa.free(api);
        var r = fetch(gpa, api, url);
        defer r.deinit();
        if (r.status() == 200) {
            if (pg.findJson(r.body(), "source")) |raw| {
                const u = try pg.unescape(gpa, raw);
                if (std.mem.startsWith(u8, u, "http")) {
                    try out.append(gpa, .{ .id = try gpa.dupe(u8, "hls"), .label = try gpa.dupe(u8, "Auto"), .ext = try gpa.dupe(u8, "mp4"), .manifest = .{ .hls = u }, .kind = .video });
                    return;
                }
                gpa.free(u);
            }
        }
    }
    const ch = kickChannel(url) orelse return;
    const api = try std.fmt.allocPrint(gpa, "https://kick.com/api/v2/channels/{s}", .{ch});
    defer gpa.free(api);
    var r = fetch(gpa, api, url);
    defer r.deinit();
    if (r.status() != 200) return;
    if (pg.findJson(r.body(), "playback_url")) |raw| {
        const u = try pg.unescape(gpa, raw);
        if (std.mem.startsWith(u8, u, "http")) {
            try out.append(gpa, .{ .id = try gpa.dupe(u8, "hls"), .label = try gpa.dupe(u8, "Live"), .ext = try gpa.dupe(u8, "mp4"), .manifest = .{ .hls = u }, .kind = .video });
            return;
        }
        gpa.free(u);
    }
}


/// Dailymotion: the page holds no media URL. The video's id is in its path,
/// and the player's metadata endpoint answers with the manifests it would play.
pub fn dailymotion(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    const id = dailymotionId(url) orelse return;
    var buf: [256]u8 = undefined;
    const meta_url = std.fmt.bufPrint(&buf, "https://www.dailymotion.com/player/metadata/video/{s}", .{id}) catch return;
    var r = fetch(gpa, meta_url, url);
    defer r.deinit();
    if (r.status() != 200) return;
    const at = std.mem.indexOf(u8, r.body(), "\"qualities\"") orelse return;
    const tail = r.body()[at..];
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, tail, i, "\"url\"")) |u_at| {
        i = u_at + 5;
        const raw = pg.findJson(tail[u_at..], "url") orelse continue;
        const unescaped = try pg.unescape(gpa, raw);
        defer gpa.free(unescaped);
        const u = try sites.undouble(gpa, unescaped);
        defer gpa.free(u);
        if (!std.mem.startsWith(u8, u, "http")) continue;
        if (std.mem.indexOf(u8, u, ".m3u8") == null and std.mem.indexOf(u8, u, ".mp4") == null) continue;
        const clean = if (std.mem.indexOfScalar(u8, u, '#')) |h| u[0..h] else u;
        if (sites.alreadyListed(out, clean)) continue;
        const is_hls = std.mem.indexOf(u8, u, ".m3u8") != null;
        const label = if (is_hls) "Auto" else "Original";
        const id_s = if (is_hls) "hls" else "mp4";
        if (is_hls) {
            try out.append(gpa, .{ .id = try gpa.dupe(u8, id_s), .label = try gpa.dupe(u8, label), .ext = try gpa.dupe(u8, "mp4"), .manifest = .{ .hls = try gpa.dupe(u8, clean) }, .kind = .video });
        } else {
            try out.append(gpa, .{ .id = try gpa.dupe(u8, id_s), .label = try gpa.dupe(u8, label), .ext = try gpa.dupe(u8, "mp4"), .url = try gpa.dupe(u8, clean), .kind = .video });
        }
    }
}

pub fn dailymotionId(url: []const u8) ?[]const u8 {
    if (std.mem.indexOf(u8, url, "/video/")) |at| {
        const rest = url[at + 7 ..];
        var end: usize = 0;
        while (end < rest.len and rest[end] != '/' and rest[end] != '?' and rest[end] != '_') : (end += 1) {}
        if (end > 0) return rest[0..end];
    }
    if (std.mem.indexOf(u8, url, "/embed/video/")) |at| {
        const rest = url[at + 13 ..];
        var end: usize = 0;
        while (end < rest.len and rest[end] != '/' and rest[end] != '?' and rest[end] != '_') : (end += 1) {}
        if (end > 0) return rest[0..end];
    }
    return null;
}

test "a dailymotion link's id is read from its path" {
    try std.testing.expectEqualStrings("xbwk6ta", dailymotionId("https://www.dailymotion.com/video/xbwk6ta").?);
    try std.testing.expectEqualStrings("xbwk6ta", dailymotionId("https://www.dailymotion.com/video/xbwk6ta_title").?);
    try std.testing.expectEqualStrings("xbwk6ta", dailymotionId("https://www.dailymotion.com/embed/video/xbwk6ta").?);
    try std.testing.expect(dailymotionId("https://www.dailymotion.com/") == null);
}
