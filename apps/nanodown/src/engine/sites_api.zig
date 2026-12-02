//! Site-specific readers for services whose streams sit behind a JSON API,
//! GraphQL call, or HTML-escaped attribute rather than plain `<video>` tags.
//! `sites.zig` stays under 600 lines by keeping these in a module of its own.
const std = @import("std");
const nanoui = @import("nanoui");
const media = @import("../model/media.zig");
const http = @import("http.zig");
const pg = @import("page.zig");
const extract = @import("extract.zig");

const httpz = http;
const fetch = extract.fetch;
const labelFor = extract.labelFor;
const sites = @import("sites.zig");

/// An environment variable's value, or `fallback` when unset. Reads at call
/// time so a credential can be supplied without rebuilding.
fn envOr(name: [:0]const u8, fallback: []const u8) []const u8 {
    if (std.c.getenv(name)) |v| {
        const s = std.mem.span(v);
        if (s.len > 0) return s;
    }
    return fallback;
}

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

/// YouTube video id from `/watch?v=...`, `youtu.be/...`, `/shorts/...`, `/live/...`.
pub fn youtubeId(url: []const u8) ?[]const u8 {
    if (std.mem.indexOf(u8, url, "v=")) |at| {
        const rest = url[at + 2 ..];
        const end = std.mem.indexOfAny(u8, rest, "&?#/") orelse rest.len;
        if (end >= 8) return rest[0..end];
    }
    for ([_][]const u8{ "youtu.be/", "/shorts/", "/live/", "/embed/" }) |pat| {
        if (std.mem.indexOf(u8, url, pat)) |at| {
            const rest = url[at + pat.len ..];
            const end = std.mem.indexOfAny(u8, rest, "?&#/") orelse rest.len;
            if (end >= 8) return rest[0..end];
        }
    }
    return null;
}

/// Asks YouTube's Innertube iOS player for direct stream URLs using the
/// API key embedded in the watch page. Returns the raw JSON response body
/// (owned by `gpa`) when it holds usable URLs.
pub fn youtubePlayer(gpa: std.mem.Allocator, url: []const u8, body: []const u8) ?[]u8 {
    const vid = youtubeId(url) orelse return null;
    const key = pg.findJson(body, "INNERTUBE_API_KEY") orelse return null;
    var endpoint_buf: [256]u8 = undefined;
    const endpoint = std.fmt.bufPrint(&endpoint_buf, "https://www.youtube.com/youtubei/v1/player?key={s}", .{key}) catch return null;
    var req_buf: [256]u8 = undefined;
    const req_body = std.fmt.bufPrint(&req_buf, "{{\"videoId\":\"{s}\",\"context\":{{\"client\":{{\"clientName\":\"IOS\",\"clientVersion\":\"20.10.4\"}}}}}}", .{vid}) catch return null;
    const headers = [_]nanoui.http.Header{
        .{ .name = "Content-Type", .value = "application/json" },
        .{ .name = "User-Agent", .value = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)" },
    };
    var r = httpz.send(gpa, .{ .url = endpoint, .method = "POST", .headers = &headers, .body = req_body, .timeout = 20 });
    defer r.deinit();
    if (r.status() != 200 or r.body().len == 0) return null;
    if (std.mem.indexOf(u8, r.body(), "\"streamingData\"") == null) return null;
    return gpa.dupe(u8, r.body()) catch null;
}

/// Facebook: `browser_native_hd_url` and `browser_native_sd_url` carry direct
/// MP4 URLs in the HTML when fetched with a desktop Chrome user-agent.
pub fn facebook(gpa: std.mem.Allocator, body: []const u8, out: *std.ArrayList(media.Format)) !void {
    const entries = [_]struct { key: []const u8, label: []const u8, height: u32 }{
        .{ .key = "browser_native_hd_url", .label = "HD", .height = 720 },
        .{ .key = "browser_native_sd_url", .label = "SD", .height = 360 },
        .{ .key = "playable_url_quality_hd", .label = "HD", .height = 720 },
        .{ .key = "playable_url", .label = "SD", .height = 360 },
    };
    for (entries) |e| {
        const raw = pg.findJson(body, e.key) orelse continue;
        const u = try pg.unescape(gpa, raw);
        errdefer gpa.free(u);
        if (!std.mem.startsWith(u8, u, "http")) {
            gpa.free(u);
            continue;
        }
        try out.append(gpa, .{
            .id = try gpa.dupe(u8, e.key),
            .label = try gpa.dupe(u8, e.label),
            .ext = try gpa.dupe(u8, "mp4"),
            .url = u,
            .height = e.height,
            .kind = .video,
        });
    }
}

/// X / Twitter: activates a guest token on `api.x.com` and queries
/// `TweetResultByRestId` for every MP4 and HLS variant, falling back to
/// `cdn.syndication.twimg.com` if needed.
pub fn xPost(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    const tid = xStatusId(url) orelse return;
    const bearer = "Bearer AAAAAAAAAAAAAAAAAAAAANRILgAAAAAAnNwIzUejRCOuH5E6I8xnZz4puTs%3D1Zv7ttfk8LF81IUq16cHjhLTvJu4FA33AGWWjCpTnA";
    const gt_headers = [_]nanoui.http.Header{
        .{ .name = "Authorization", .value = bearer },
        httpz.user_agent,
    };
    var gt_resp = httpz.send(gpa, .{ .url = "https://api.x.com/1.1/guest/activate.json", .method = "POST", .headers = &gt_headers, .body = "", .timeout = 15 });
    defer gt_resp.deinit();
    if (gt_resp.status() == 200) {
        if (pg.findJson(gt_resp.body(), "guest_token")) |gt| {
            var u_buf: [2048]u8 = undefined;
            const gql = std.fmt.bufPrint(
                &u_buf,
                "https://api.x.com/graphql/0hWvDhmW8YQ-S_ib3azIrw/TweetResultByRestId?variables=%7B%22tweetId%22%3A%22{s}%22%2C%22withCommunity%22%3Afalse%2C%22includePromotedContent%22%3Afalse%2C%22withVoice%22%3Afalse%7D&features=%7B%22creator_subscriptions_tweet_preview_api_enabled%22%3Atrue%2C%22communities_web_enable_tweet_community_results_fetch%22%3Atrue%2C%22c9s_tweet_anatomy_moderator_badge_enabled%22%3Atrue%2C%22articles_preview_enabled%22%3Atrue%2C%22responsive_web_edit_tweet_api_enabled%22%3Atrue%2C%22graphql_is_translatable_rweb_tweet_is_translatable_enabled%22%3Atrue%2C%22view_counts_everywhere_api_enabled%22%3Atrue%2C%22longform_notetweets_consumption_enabled%22%3Atrue%2C%22responsive_web_twitter_article_tweet_consumption_enabled%22%3Atrue%2C%22tweet_awards_web_tipping_enabled%22%3Afalse%2C%22creator_subscriptions_quote_tweet_preview_api_enabled%22%3Afalse%2C%22freedom_of_speech_not_reach_fetch_enabled%22%3Atrue%2C%22standardized_nudges_misinfo%22%3Atrue%2C%22tweet_with_visibility_results_prefer_gql_limited_actions_policy_enabled%22%3Atrue%2C%22rweb_video_timestamps_enabled%22%3Atrue%2C%22longform_notetweets_rich_text_read_enabled%22%3Atrue%2C%22longform_notetweets_inline_media_enabled%22%3Atrue%2C%22responsive_web_enhance_cards_enabled%22%3Afalse%7D",
                .{tid},
            ) catch "";
            if (gql.len > 0) {
                const headers = [_]nanoui.http.Header{
                    .{ .name = "Authorization", .value = bearer },
                    .{ .name = "x-guest-token", .value = gt },
                    httpz.user_agent,
                };
                var res = httpz.send(gpa, .{ .url = gql, .headers = &headers, .timeout = 15 });
                defer res.deinit();
                if (res.status() == 200) try collectXVariants(gpa, res.body(), out);
            }
        }
    }
    if (out.items.len == 0) {
        var s_buf: [160]u8 = undefined;
        const syn = std.fmt.bufPrint(&s_buf, "https://cdn.syndication.twimg.com/tweet-result?id={s}&token=42", .{tid}) catch return;
        var sr = fetch(gpa, syn, url);
        defer sr.deinit();
        if (sr.status() == 200) try collectXVariants(gpa, sr.body(), out);
    }
}

fn collectXVariants(gpa: std.mem.Allocator, body: []const u8, out: *std.ArrayList(media.Format)) !void {
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, body, i, "https://video.twimg.com/")) |at| {
        var end = at;
        while (end < body.len and body[end] != '"' and body[end] != '\\' and body[end] != ' ') : (end += 1) {}
        const u = body[at..end];
        i = end;
        if (std.mem.indexOf(u8, u, ".mp4") == null and std.mem.indexOf(u8, u, ".m3u8") == null) continue;
        // Deduplicate by URL.
        var dup = false;
        for (out.items) |f| {
            const have = if (f.manifest) |mf| switch (mf) {
                .hls => |h| h,
                .dash => |d| d,
            } else f.url;
            if (std.mem.eql(u8, have, u)) {
                dup = true;
                break;
            }
        }
        if (dup) continue;
        const is_hls = std.mem.indexOf(u8, u, ".m3u8") != null;
        const h = heightFromDims(u);
        if (is_hls) {
            try out.append(gpa, .{
                .id = try gpa.dupe(u8, "hls"),
                .label = try gpa.dupe(u8, "Auto"),
                .ext = try gpa.dupe(u8, "mp4"),
                .manifest = .{ .hls = try gpa.dupe(u8, u) },
                .kind = .video,
            });
        } else {
            var lbuf: [16]u8 = undefined;
            const lbl = if (h > 0) (std.fmt.bufPrint(&lbuf, "{d}p", .{h}) catch "MP4") else "MP4";
            try out.append(gpa, .{
                .id = try gpa.dupe(u8, lbl),
                .label = try gpa.dupe(u8, lbl),
                .ext = try gpa.dupe(u8, "mp4"),
                .url = try gpa.dupe(u8, u),
                .height = h,
                .kind = .video,
            });
        }
    }
}

fn heightFromDims(u: []const u8) u32 {
    var it = std.mem.splitScalar(u8, u, '/');
    while (it.next()) |seg| {
        const x = std.mem.indexOfScalar(u8, seg, 'x') orelse continue;
        const w = std.fmt.parseInt(u32, seg[0..x], 10) catch continue;
        const h = std.fmt.parseInt(u32, seg[x + 1 ..], 10) catch continue;
        if (w >= 100 and h >= 100) return h;
    }
    return 0;
}

pub fn xStatusId(url: []const u8) ?[]const u8 {
    const at = std.mem.indexOf(u8, url, "/status/") orelse return null;
    const rest = url[at + 8 ..];
    var end: usize = 0;
    while (end < rest.len and std.ascii.isDigit(rest[end])) : (end += 1) {}
    return if (end > 0) rest[0..end] else null;
}

/// Mixcloud: GraphQL `cloudcastLookup` hands back `streamInfo.hlsUrl` XORed
/// with Mixcloud's static key; decoding it yields the `.m3u8` master playlist.
pub fn mixcloud(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    const pair = mixcloudPath(url) orelse return;
    const q = try std.fmt.allocPrint(
        gpa,
        "{{\"query\":\"query {{ cloudcastLookup(lookup: {{username: \\\"{s}\\\", slug: \\\"{s}\\\"}}) {{ name streamInfo {{ hlsUrl url }} }} }}\"}}",
        .{ pair.user, pair.slug },
    );
    defer gpa.free(q);
    const headers = [_]nanoui.http.Header{
        .{ .name = "Content-Type", .value = "application/json" },
        httpz.user_agent,
    };
    var r = httpz.send(gpa, .{ .url = "https://app.mixcloud.com/graphql", .method = "POST", .headers = &headers, .body = q, .timeout = 15 });
    defer r.deinit();
    if (r.status() != 200) return;
    const enc = pg.findJson(r.body(), "hlsUrl") orelse return;
    const dec = decodeMixcloud(gpa, enc) catch return;
    if (!std.mem.startsWith(u8, dec, "http")) {
        gpa.free(dec);
        return;
    }
    try out.append(gpa, .{
        .id = try gpa.dupe(u8, "hls"),
        .label = try gpa.dupe(u8, "Audio"),
        .ext = try gpa.dupe(u8, "mp4"),
        .manifest = .{ .hls = dec },
        .kind = .audio,
    });
}

fn mixcloudPath(url: []const u8) ?struct { user: []const u8, slug: []const u8 } {
    const host_at = std.mem.indexOf(u8, url, "mixcloud.com/") orelse return null;
    const rest = url[host_at + "mixcloud.com/".len ..];
    const s1 = std.mem.indexOfScalar(u8, rest, '/') orelse return null;
    const user = rest[0..s1];
    const after = rest[s1 + 1 ..];
    const end = std.mem.indexOfAny(u8, after, "/?#") orelse after.len;
    const slug = after[0..end];
    if (user.len == 0 or slug.len == 0) return null;
    return .{ .user = user, .slug = slug };
}

pub fn decodeMixcloud(gpa: std.mem.Allocator, enc: []const u8) ![]u8 {
    const n = try std.base64.standard.Decoder.calcSizeForSlice(enc);
    const buf = try gpa.alloc(u8, n);
    errdefer gpa.free(buf);
    try std.base64.standard.Decoder.decode(buf, enc);
    const key = "IFYOUWANTTHEARTISTSTOGETPAIDDONOTDOWNLOADFROMMIXCLOUD";
    for (buf, 0..) |*b, i| b.* ^= key[i % key.len];
    return buf;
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

fn segmentAt(s: []const u8) ?[]const u8 {
    const end = std.mem.indexOfAny(u8, s, "/?#") orelse s.len;
    return if (end > 0) s[0..end] else null;
}

fn lastSegment(url: []const u8) ?[]const u8 {
    const no_q = if (std.mem.indexOfAny(u8, url, "?#")) |q| url[0..q] else url;
    const trimmed = std.mem.trimEnd(u8, no_q, "/");
    const slash = std.mem.lastIndexOfScalar(u8, trimmed, '/') orelse return null;
    const seg = trimmed[slash + 1 ..];
    return if (seg.len > 0) seg else null;
}

fn twitchLogin(url: []const u8) ?[]const u8 {
    const at = std.mem.indexOf(u8, url, "twitch.tv/") orelse return null;
    const rest = url[at + "twitch.tv/".len ..];
    const seg = segmentAt(rest) orelse return null;
    if (std.mem.eql(u8, seg, "videos") or std.mem.eql(u8, seg, "directory")) return null;
    return seg;
}

fn kickChannel(url: []const u8) ?[]const u8 {
    const at = std.mem.indexOf(u8, url, "kick.com/") orelse return null;
    return segmentAt(url[at + "kick.com/".len ..]);
}

fn urlEncode(gpa: std.mem.Allocator, s: []const u8) ![]u8 {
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

test "mixcloud xor key decodes an hls url" {
    const enc = "ITItPyZtbmE1OyxrLDssKj87JjBhJCo5fzIsJzE9K2A8KDx4YilgJ2t2fXdiKSphJWEtZSV6a216NGNsd203LGglY21+MmVnZn5zIWR8JGYia39hd3sgLG4oYS1xJXV/e3gsfXV6dSwxaS13YHg0ZnV8ZWAsdWxjbXsYeH05eyZrISItOiEwYCchMCE3eSN/Onk=";
    const dec = try decodeMixcloud(std.testing.allocator, enc);
    defer std.testing.allocator.free(dec);
    try std.testing.expect(std.mem.startsWith(u8, dec, "https://aod.mixcloud.com/secure/hls/"));
    try std.testing.expect(std.mem.endsWith(u8, dec, ".m3u8"));
}

test "youtube and x ids are parsed from standard links" {
    try std.testing.expectEqualStrings("dQw4w9WgXcQ", youtubeId("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=5s").?);
    try std.testing.expectEqualStrings("dQw4w9WgXcQ", youtubeId("https://youtu.be/dQw4w9WgXcQ?si=1").?);
    try std.testing.expectEqualStrings("2120912865658077388", xStatusId("https://x.com/handsher_NGU/status/2120912865658077388").?);
}

// --- more sites, ported from cobalt's api/src/processing/services ----------

/// Appends a single-file video, freeing nothing the caller owns.
fn addVideo(gpa: std.mem.Allocator, out: *std.ArrayList(media.Format), url: []const u8, height: u32) !void {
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

/// TikTok: the post id resolves a `/@i/video/<id>` page whose rehydration
/// JSON carries `playAddr` — a direct MP4 (photo posts carry none).
pub fn tiktok(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    const post_id = tiktokPostId(url) orelse return;
    var u_buf: [160]u8 = undefined;
    const api = std.fmt.bufPrint(&u_buf, "https://www.tiktok.com/@i/video/{s}", .{post_id}) catch return;
    var r = fetch(gpa, api, "https://www.tiktok.com/");
    defer r.deinit();
    if (r.status() != 200) return;
    const u = try tiktokPlayAddr(gpa, r.body());
    defer gpa.free(u);
    if (u.len == 0) return;
    try addVideo(gpa, out, u, 0);
}

/// The rehydration blob's `playAddr` (a direct MP4), unescaped. Empty when the
/// post carries none (a photo post) or the field is missing.
pub fn tiktokPlayAddr(gpa: std.mem.Allocator, body: []const u8) ![]u8 {
    const raw = pg.findJson(body, "playAddr") orelse return gpa.dupe(u8, "");
    const u = try pg.unescape(gpa, raw);
    if (u.len > 0 and std.mem.indexOf(u8, u, "imagePost") == null) return u;
    gpa.free(u);
    return gpa.dupe(u8, "");
}

pub fn tiktokPostId(url: []const u8) ?[]const u8 {
    if (std.mem.indexOf(u8, url, "/video/")) |at| {
        const rest = url[at + "/video/".len ..];
        var end: usize = 0;
        while (end < rest.len and std.ascii.isDigit(rest[end])) : (end += 1) {}
        if (end > 0) return rest[0..end];
    }
    return null;
}

/// Loom: a `transcoded-url` (then `raw-url`) POST answers a signed `.mp4`.
pub fn loom(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    const id = loomId(url) orelse return;
    var ref_buf: [220]u8 = undefined;
    const referer = std.fmt.bufPrint(&ref_buf, "https://www.loom.com/share/{s}", .{id}) catch return;
    var ck_buf: [260]u8 = undefined;
    const cookie = std.fmt.bufPrint(&ck_buf, "loom_referral_video={s};", .{id}) catch return;
    const endpoints = [_][]const u8{ "transcoded-url", "raw-url" };
    for (endpoints) |ep| {
        var u_buf: [200]u8 = undefined;
        const api = std.fmt.bufPrint(&u_buf, "https://www.loom.com/api/campaigns/sessions/{s}/{s}", .{ id, ep }) catch continue;
        const payload = "{\"force_original\":false,\"password\":null,\"anonID\":null,\"deviceID\":null}";
        const headers = [_]nanoui.http.Header{
            .{ .name = "Content-Type", .value = "application/json" },
            .{ .name = "Origin", .value = "https://www.loom.com" },
            .{ .name = "Referer", .value = referer },
            .{ .name = "Cookie", .value = cookie },
            .{ .name = "x-loom-request-source", .value = "loom_web_be851af" },
            httpz.user_agent,
        };
        var r = httpz.send(gpa, .{ .url = api, .method = "POST", .headers = &headers, .body = payload, .timeout = 15 });
        defer r.deinit();
        if (r.status() != 200) continue;
        if (pg.findJson(r.body(), "url")) |raw| {
            if (std.mem.indexOf(u8, raw, ".mp4") != null) {
                const u = try pg.unescape(gpa, raw);
                defer gpa.free(u);
                try addVideo(gpa, out, u, 0);
                return;
            }
        }
    }
}

pub fn loomId(url: []const u8) ?[]const u8 {
    if (std.mem.indexOf(u8, url, "/share/")) |at| {
        const rest = url[at + "/share/".len ..];
        var end: usize = 0;
        while (end < rest.len and rest[end] != '/' and rest[end] != '?' and rest[end] != '#') : (end += 1) {}
        if (end > 0) return rest[0..end];
    }
    return null;
}

/// Pinterest: the pin page embeds `v1.pinimg.com/videos/…​.mp4`.
pub fn pinterest(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    var r = fetch(gpa, url, "https://www.pinterest.com/");
    defer r.deinit();
    if (r.status() != 200) return;
    const body = r.body();
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, body, i, "\"url\":\"https://v1.pinimg.com/videos/")) |at| {
        const from = at + "\"url\":\"".len;
        var end = from;
        while (end < body.len and body[end] != '"') : (end += 1) {}
        i = end;
        const raw = body[from..end];
        if (std.mem.indexOf(u8, raw, ".mp4") == null) continue;
        const u = try pg.unescape(gpa, raw);
        defer gpa.free(u);
        try addVideo(gpa, out, u, 0);
        return;
    }
}

/// Tumblr: the blog's permalink API returns the post's video `media.url`.
pub fn tumblr(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    const id = tumblrId(url) orelse return;
    const host = pg.hostOf(url);
    var dom_buf: [200]u8 = undefined;
    const domain = blk: {
        if (std.mem.endsWith(u8, host, ".tumblr.com")) {
            const sub = host[0 .. host.len - ".tumblr.com".len];
            if (sub.len > 0 and !std.mem.eql(u8, sub, "www") and !std.mem.eql(u8, sub, "at"))
                break :blk std.fmt.bufPrint(&dom_buf, "{s}.tumblr.com", .{sub}) catch return;
        }
        if (std.mem.indexOf(u8, url, ".tumblr.com/")) |at| {
            const rest = url[at + ".tumblr.com/".len ..];
            var end: usize = 0;
            while (end < rest.len and rest[end] != '/') : (end += 1) {}
            if (end > 0 and !std.mem.eql(u8, rest[0..end], "post"))
                break :blk std.fmt.bufPrint(&dom_buf, "{s}.tumblr.com", .{rest[0..end]}) catch return;
        }
        return;
    };
    // Tumblr's permalink API needs a key; supply one (cobalt's is not public).
    const api_key = envOr("NANODOWN_TUMBLR_API_KEY", "");
    if (api_key.len == 0) return;
    var u_buf: [512]u8 = undefined;
    const api = std.fmt.bufPrint(&u_buf, "https://api-http2.tumblr.com/v2/blog/{s}/posts/{s}/permalink?api_key={s}", .{ domain, id, api_key }) catch return;
    const headers = [_]nanoui.http.Header{
        .{ .name = "User-Agent", .value = "Tumblr/iPhone/33.3/333010/17.3.1/tumblr" },
        .{ .name = "X-Version", .value = "iPhone/33.3/333010/17.3.1/tumblr" },
    };
    var r = httpz.send(gpa, .{ .url = api, .headers = &headers, .timeout = 15 });
    defer r.deinit();
    if (r.status() != 200) return;
    const body = r.body();
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, body, i, "https://")) |at| {
        var end = at + "https://".len;
        while (end < body.len and body[end] != '"' and body[end] != '\\') : (end += 1) {}
        i = end;
        const raw = body[at..end];
        if (std.mem.indexOf(u8, raw, ".mp4") == null) continue;
        const u = try pg.unescape(gpa, raw);
        defer gpa.free(u);
        try addVideo(gpa, out, u, 0);
        return;
    }
}

pub fn tumblrId(url: []const u8) ?[]const u8 {
    // `…/post/<id>` or the short `blogname/<id>` form.
    if (std.mem.indexOf(u8, url, "/post/")) |at| {
        const rest = url[at + "/post/".len ..];
        var end: usize = 0;
        while (end < rest.len and std.ascii.isDigit(rest[end])) : (end += 1) {}
        if (end > 0) return rest[0..end];
    }
    const host = pg.hostOf(url);
    if (std.mem.endsWith(u8, host, ".tumblr.com")) {
        const host_at = std.mem.indexOf(u8, url, host) orelse return null;
        const after = url[host_at + host.len ..];
        const rest0 = if (after.len > 0 and after[0] == '/') after[1..] else after;
        const slash = std.mem.indexOfScalar(u8, rest0, '/') orelse rest0.len;
        const tail = if (slash < rest0.len) rest0[slash + 1 ..] else "";
        var end: usize = 0;
        while (end < tail.len and std.ascii.isDigit(tail[end])) : (end += 1) {}
        if (end > 0) return tail[0..end];
    }
    return null;
}

/// Newgrounds: `/portal/video/<id>` with `X-Requested-With` answers JSON
/// whose first `sources` entry is the best MP4.
pub fn newgrounds(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    const id = ngId(url) orelse return;
    var u_buf: [160]u8 = undefined;
    const api = std.fmt.bufPrint(&u_buf, "https://www.newgrounds.com/portal/video/{s}", .{id}) catch return;
    const headers = [_]nanoui.http.Header{
        httpz.user_agent,
        .{ .name = "X-Requested-With", .value = "XMLHttpRequest" },
    };
    var r = httpz.send(gpa, .{ .url = api, .headers = &headers, .timeout = 15 });
    defer r.deinit();
    if (r.status() != 200) return;
    const body = r.body();
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, body, i, "\"src\":\"http")) |at| {
        const from = at + "\"src\":\"".len;
        var end = from;
        while (end < body.len and body[end] != '"') : (end += 1) {}
        i = end;
        const raw = body[from..end];
        if (std.mem.indexOf(u8, raw, ".mp4") == null) continue;
        const u = try pg.unescape(gpa, raw);
        defer gpa.free(u);
        try addVideo(gpa, out, u, 0);
        return;
    }
}

fn ngId(url: []const u8) ?[]const u8 {
    // A portal link is `…/portal/view/<id>` (or `…/portal/video/<id>`).
    const markers = [_][]const u8{ "/portal/view/", "/portal/video/" };
    for (markers) |m| {
        if (std.mem.indexOf(u8, url, m)) |at| {
            const rest = url[at + m.len ..];
            var end: usize = 0;
            while (end < rest.len and std.ascii.isDigit(rest[end])) : (end += 1) {}
            if (end > 0) return rest[0..end];
        }
    }
    return null;
}

/// Reddit: `comments/<id>.json` carries `secure_media.reddit_video`; its
/// `fallback_url` is a DASH video with a companion audio file beside it.
pub fn reddit(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    const id = redditId(url) orelse return;
    var u_buf: [200]u8 = undefined;
    const api = std.fmt.bufPrint(&u_buf, "https://www.reddit.com/comments/{s}.json", .{id}) catch return;
    var r = fetch(gpa, api, "https://www.reddit.com/");
    defer r.deinit();
    if (r.status() != 200) return;
    const fb = pg.findJson(r.body(), "fallback_url") orelse return;
    const fb_full = try pg.unescape(gpa, fb);
    defer gpa.free(fb_full);
    var a_buf: [600]u8 = undefined;
    const parts = redditParts(fb_full, &a_buf);
    const video = parts.video;
    if (video.len == 0) return;
    var have_audio = false;
    if (parts.audio.len > 0) {
        var p = httpz.probe(gpa, parts.audio, "https://www.reddit.com/");
        defer p.deinit();
        have_audio = p.status == 200 or p.status == 206;
    }
    var f: media.Format = .{
        .id = try gpa.dupe(u8, "0"),
        .ext = try gpa.dupe(u8, "mp4"),
        .url = try gpa.dupe(u8, video),
        .kind = .video,
    };
    if (have_audio) f.audio_url = try gpa.dupe(u8, parts.audio);
    f.label = try labelFor(gpa, f);
    try out.append(gpa, f);
}

const RedditParts = struct { video: []const u8 = "", audio: []const u8 = "" };

/// Splits a Reddit `fallback_url` into its video (query stripped) and the
/// companion audio URL cobalt derives: `…/DASH_audio.mp4` or `<base>_audio.mp4`.
fn redditParts(fb: []const u8, a_buf: []u8) RedditParts {
    const q = std.mem.indexOfScalar(u8, fb, '?') orelse fb.len;
    const video = fb[0..q];
    var parts: RedditParts = .{ .video = video };
    if (std.mem.indexOf(u8, video, "DASH")) |dat| {
        parts.audio = std.fmt.bufPrint(a_buf, "{s}audio", .{video[0..dat]}) catch "";
    } else if (std.mem.endsWith(u8, video, ".mp4")) {
        parts.audio = std.fmt.bufPrint(a_buf, "{s}_audio.mp4", .{video[0 .. video.len - ".mp4".len]}) catch "";
    }
    return parts;
}

pub fn redditId(url: []const u8) ?[]const u8 {
    if (std.mem.indexOf(u8, url, "/comments/")) |at| {
        const rest = url[at + "/comments/".len ..];
        var end: usize = 0;
        while (end < rest.len and rest[end] != '/' and rest[end] != '?' and rest[end] != '#') : (end += 1) {}
        if (end > 0) return rest[0..end];
    }
    if (std.mem.indexOf(u8, url, "redd.it/")) |at| {
        const rest = url[at + "redd.it/".len ..];
        var end: usize = 0;
        while (end < rest.len and rest[end] != '/' and rest[end] != '?' and rest[end] != '#') : (end += 1) {}
        if (end > 0) return rest[0..end];
    }
    return null;
}

/// Bluesky: `getPostThread` exposes a `video.bsky.app/watch/…` master; its
/// renditions live on `video.cdn.bsky.app/hls/`.
pub fn bluesky(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    const ids = bskyIds(url) orelse return;
    var u_buf: [400]u8 = undefined;
    const api = std.fmt.bufPrint(&u_buf, "https://public.api.bsky.app/xrpc/app.bsky.feed.getPostThread?depth=0&parentHeight=0&uri=at://{s}/app.bsky.feed.post/{s}", .{ ids.user, ids.post }) catch return;
    var r = fetch(gpa, api, "https://bsky.app/");
    defer r.deinit();
    if (r.status() != 200) return;
    const pl = pg.findJson(r.body(), "playlist") orelse return;
    const raw = try pg.unescape(gpa, pl);
    errdefer gpa.free(raw);
    const master = if (std.mem.replaceOwned(u8, gpa, raw, "video.bsky.app/watch/", "video.cdn.bsky.app/hls/")) |m| blk: {
        gpa.free(raw);
        break :blk m;
    } else |_| raw;
    errdefer gpa.free(master);
    try out.append(gpa, .{
        .id = try gpa.dupe(u8, "hls"),
        .label = try gpa.dupe(u8, "Auto"),
        .ext = try gpa.dupe(u8, "mp4"),
        .manifest = .{ .hls = master },
        .kind = .video,
    });
}

const BskyIds = struct { user: []const u8, post: []const u8 };

fn bskyIds(url: []const u8) ?BskyIds {
    const at = std.mem.indexOf(u8, url, "/profile/") orelse return null;
    var rest = url[at + "/profile/".len ..];
    const uend = std.mem.indexOfScalar(u8, rest, '/') orelse return null;
    const user = rest[0..uend];
    rest = rest[uend + 1 ..];
    if (!std.mem.startsWith(u8, rest, "post/")) return null;
    rest = rest["post/".len ..];
    var pend: usize = 0;
    while (pend < rest.len and rest[pend] != '/' and rest[pend] != '?' and rest[pend] != '#') : (pend += 1) {}
    if (pend == 0) return null;
    return .{ .user = user, .post = rest[0..pend] };
}

/// VK: an anonymous token (bound to a device id) unlocks `video.get`, whose
/// `files` carry `mp4_<height>` direct URLs.
pub fn vk(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    const ids = vkIds(url) orelse return;
    const dev = vkDeviceId();
    // VK's anonym-token flow needs the app's client secret; supply it via env.
    const secret = envOr("NANODOWN_VK_CLIENT_SECRET", "");
    if (secret.len == 0) return;
    var t_buf: [320]u8 = undefined;
    const auth = std.fmt.bufPrint(&t_buf, "https://api.vk.ru/method/auth.getAnonymToken?client_id=51552953&client_secret={s}&device_id={s}&v=5.274", .{ secret, dev }) catch return;
    const agent = "com.vk.vkvideo.prod/1955 (iPhone, iOS 16.7.15, iPhone10,4, Scale/2.0) SAK/1.135";
    const ah = [_]nanoui.http.Header{.{ .name = "User-Agent", .value = agent }};
    var tr = httpz.send(gpa, .{ .url = auth, .headers = &ah, .timeout = 15 });
    defer tr.deinit();
    if (tr.status() != 200) return;
    const token = pg.findJson(tr.body(), "token") orelse return;
    var b_buf: [600]u8 = undefined;
    const payload = std.fmt.bufPrint(&b_buf, "anonymous_token={s}&device_id={s}&lang=en&v=5.274&videos={s}", .{ token, dev, ids }) catch return;
    const vh = [_]nanoui.http.Header{
        .{ .name = "Content-Type", .value = "application/x-www-form-urlencoded; charset=utf-8" },
        .{ .name = "User-Agent", .value = agent },
    };
    var vr = httpz.send(gpa, .{ .url = "https://api.vkvideo.ru/method/video.get", .method = "POST", .headers = &vh, .body = payload, .timeout = 15 });
    defer vr.deinit();
    if (vr.status() != 200) return;
    const body = vr.body();
    var best_h: u32 = 0;
    var best: ?[]const u8 = null;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, body, i, "\"mp4_")) |at| {
        var hend = at + "\"mp4_".len;
        const hstart = hend;
        while (hend < body.len and std.ascii.isDigit(body[hend])) : (hend += 1) {}
        if (hend == hstart) {
            i = at + 5;
            continue;
        }
        if (hend + 2 >= body.len or body[hend] != '"' or body[hend + 1] != ':') {
            i = hend;
            continue;
        }
        var ufrom = hend + 2;
        if (ufrom >= body.len or body[ufrom] != '"') {
            i = ufrom;
            continue;
        }
        ufrom += 1;
        var uend = ufrom;
        while (uend < body.len and body[uend] != '"') : (uend += 1) {}
        i = uend;
        const h = std.fmt.parseInt(u32, body[hstart..hend], 10) catch 0;
        if (h >= best_h) {
            best_h = h;
            best = body[ufrom..uend];
        }
    }
    if (best) |u| {
        const uc = try pg.unescape(gpa, u);
        defer gpa.free(uc);
        try addVideo(gpa, out, uc, best_h);
    }
}

fn vkDeviceId() [32]u8 {
    // A device id only has to be unique-ish; a pair of monotonic counters is
    // enough, and needs no io handle or entropy source.
    const Counter = struct {
        var a: std.atomic.Value(u64) = std.atomic.Value(u64).init(0);
        var b: std.atomic.Value(u64) = std.atomic.Value(u64).init(0x9e3779b97f4a7c15);
    };
    const lo = Counter.a.fetchAdd(1, .monotonic);
    const hi = Counter.b.fetchAdd(1, .monotonic);
    var seed: [16]u8 = undefined;
    std.mem.writeInt(u64, seed[0..8], lo, .little);
    std.mem.writeInt(u64, seed[8..16], hi, .little);
    const hex = "0123456789ABCDEF";
    var out: [32]u8 = undefined;
    for (seed, 0..) |byte, i| {
        out[i * 2] = hex[byte >> 4];
        out[i * 2 + 1] = hex[byte & 0xf];
    }
    return out;
}

fn vkIds(url: []const u8) ?[]const u8 {
    const at = std.mem.indexOf(u8, url, "video") orelse return null;
    const rest = url[at + "video".len ..];
    var end: usize = 0;
    if (end < rest.len and rest[end] == '-') end += 1;
    const ds = end;
    while (end < rest.len and std.ascii.isDigit(rest[end])) : (end += 1) {}
    if (end == ds) return null;
    if (end >= rest.len or rest[end] != '_') return null;
    end += 1;
    const vs = end;
    while (end < rest.len and std.ascii.isDigit(rest[end])) : (end += 1) {}
    if (end == vs) return null;
    var full_end = end;
    if (end < rest.len and rest[end] == '_') {
        end += 1;
        const as = end;
        while (end < rest.len and rest[end] != '?' and rest[end] != '/' and rest[end] != '#') : (end += 1) {}
        if (end > as) full_end = end;
    }
    return rest[0..full_end];
}

/// OK.ru: the `OKVideo` `data-options` attribute (HTML-escaped) holds a
/// `flashvars.metadata` JSON string; its `videos` array lists MP4s by height.
pub fn ok(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    var r = fetch(gpa, url, "https://ok.ru/");
    defer r.deinit();
    if (r.status() != 200) return;
    const body = r.body();
    const at = std.mem.indexOf(u8, body, "data-options=\"") orelse return;
    const from = at + "data-options=\"".len;
    var end = from;
    while (end < body.len and body[end] != '"') : (end += 1) {}
    if (end >= body.len) return;
    const opts = std.mem.replaceOwned(u8, gpa, body[from..end], "&quot;", "\"") catch return;
    defer gpa.free(opts);
    const meta_key = "\"metadata\":\"";
    const m_at = std.mem.indexOf(u8, opts, meta_key) orelse return;
    const m_from = m_at + meta_key.len;
    var m_end = m_from;
    while (m_end < opts.len) : (m_end += 1) {
        if (opts[m_end] == '\\') {
            m_end += 1;
            continue;
        }
        if (opts[m_end] == '"') break;
    }
    if (m_end > opts.len) m_end = opts.len;
    const meta = pg.unescape(gpa, opts[m_from..m_end]) catch return;
    defer gpa.free(meta);
    const pick = okBestMp4(meta);
    if (pick.url.len > 0) {
        const uc = try pg.unescape(gpa, pick.url);
        defer gpa.free(uc);
        try addVideo(gpa, out, uc, pick.height);
    }
}

const OkPick = struct { url: []const u8 = "", height: u32 = 0 };

/// The highest-by-name MP4 in OK's `flashvars.metadata`. Each entry reads
/// `{"name":"full","url":"…","height":1080}`; cobalt ranks by `name`.
fn okBestMp4(meta: []const u8) OkPick {
    var best: OkPick = .{};
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, meta, i, "\"url\":\"http")) |u_at| {
        const uf = u_at + "\"url\":\"".len;
        var ue = uf;
        while (ue < meta.len and meta[ue] != '"') : (ue += 1) {}
        i = ue;
        const raw = meta[uf..ue];
        if (std.mem.indexOf(u8, raw, ".mp4") == null) continue;
        // Bound the context to this entry's own `{…`, so a previous entry's
        // `name` cannot leak in.
        const obj_start = std.mem.lastIndexOfScalar(u8, meta[0..u_at], '{') orelse 0;
        const ctx = meta[obj_start..u_at];
        const name = pg.findJson(ctx, "name") orelse "";
        const h = okHeightFromName(name);
        if (h >= best.height) best = .{ .url = raw, .height = h };
    }
    return best;
}

fn okHeightFromName(name: []const u8) u32 {
    const names = [_][]const u8{ "ultra", "quad", "full", "hd", "sd", "low", "lowest", "mobile" };
    const heights = [_]u32{ 2160, 1440, 1080, 720, 480, 360, 240, 144 };
    for (names, heights) |n, h| {
        if (std.mem.eql(u8, name, n)) return h;
    }
    return 0;
}

/// Rutube: `api/play/options/<id>` carries `video_balancer.m3u8`, a master playlist.
pub fn rutube(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    const id = rutubeId(url) orelse return;
    var u_buf: [200]u8 = undefined;
    const api = std.fmt.bufPrint(&u_buf, "https://rutube.ru/api/play/options/{s}/?no_404=true&referer&pver=v2", .{id}) catch return;
    var r = fetch(gpa, api, "https://rutube.ru/");
    defer r.deinit();
    if (r.status() != 200) return;
    const m = pg.findJson(r.body(), "m3u8") orelse return;
    const u = try pg.unescape(gpa, m);
    errdefer gpa.free(u);
    try out.append(gpa, .{
        .id = try gpa.dupe(u8, "hls"),
        .label = try gpa.dupe(u8, "Auto"),
        .ext = try gpa.dupe(u8, "mp4"),
        .manifest = .{ .hls = u },
        .kind = .video,
    });
}

fn rutubeId(url: []const u8) ?[]const u8 {
    if (std.mem.indexOf(u8, url, "/video/")) |at| {
        const rest = url[at + "/video/".len ..];
        var end: usize = 0;
        while (end < rest.len and rest[end] != '/' and rest[end] != '?' and rest[end] != '#') : (end += 1) {}
        if (end > 0) return rest[0..end];
    }
    return null;
}

/// Snapchat: a spotlight's `<link rel=preload as=video>` or a story's
/// `__NEXT_DATA__` `mediaUrl` points at the CDN MP4.
pub fn snapchat(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    var r = fetch(gpa, url, "https://www.snapchat.com/");
    defer r.deinit();
    if (r.status() != 200) return;
    const body = r.body();
    if (std.mem.indexOf(u8, body, "as=\"video\"") != null) {
        var i: usize = 0;
        while (std.mem.indexOfPos(u8, body, i, "href=\"https://")) |at| {
            const from = at + "href=\"".len;
            var end = from;
            while (end < body.len and body[end] != '"') : (end += 1) {}
            i = end;
            const raw = body[from..end];
            if (std.mem.indexOf(u8, raw, ".sc-cdn.net") == null) continue;
            const u = try pg.unescape(gpa, raw);
            defer gpa.free(u);
            try addVideo(gpa, out, u, 0);
            return;
        }
    }
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, body, i, "\"mediaUrl\":\"https://")) |at| {
        const from = at + "\"mediaUrl\":\"".len;
        var end = from;
        while (end < body.len and body[end] != '"') : (end += 1) {}
        i = end;
        const raw = body[from..end];
        if (std.mem.indexOf(u8, raw, ".mp4") == null) continue;
        const u = try pg.unescape(gpa, raw);
        defer gpa.free(u);
        try addVideo(gpa, out, u, 0);
        return;
    }
}

/// Instagram: a public post's page still embeds an `.m3u8` or a `video_url`
/// in its script data. (The full GraphQL+cookie path cobalt uses is heavier;
/// this reads what a logged-out fetch can see.)
pub fn instagram(gpa: std.mem.Allocator, url: []const u8, out: *std.ArrayList(media.Format)) !void {
    var r = fetch(gpa, url, "https://www.instagram.com/");
    defer r.deinit();
    if (r.status() != 200) return;
    const body = r.body();
    if (pg.findAnyUrl(body, ".m3u8")) |raw| {
        const esc = try pg.unescape(gpa, raw);
        errdefer gpa.free(esc);
        const u = try pg.absolute(gpa, url, esc);
        gpa.free(esc);
        errdefer gpa.free(u);
        try out.append(gpa, .{
            .id = try gpa.dupe(u8, "hls"),
            .label = try gpa.dupe(u8, "Auto"),
            .ext = try gpa.dupe(u8, "mp4"),
            .manifest = .{ .hls = u },
            .kind = .video,
        });
        return;
    }
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, body, i, "\"video_url\":\"https://")) |at| {
        const from = at + "\"video_url\":\"".len;
        var end = from;
        while (end < body.len and body[end] != '"') : (end += 1) {}
        i = end;
        const raw = body[from..end];
        const u = try pg.unescape(gpa, raw);
        defer gpa.free(u);
        try addVideo(gpa, out, u, 0);
        return;
    }
}

// --- id / pure-parsing tests --------------------------------------------

test "tiktok, loom, reddit, rutube, tumblr, newgrounds ids are read from links" {
    try std.testing.expectEqualStrings("7231234567890123456", tiktokPostId("https://www.tiktok.com/@user/video/7231234567890123456?is_from_webapp=1").?);
    try std.testing.expect(tiktokPostId("https://www.tiktok.com/@user") == null);
    try std.testing.expectEqualStrings("abc123XYZ", loomId("https://www.loom.com/share/abc123XYZ").?);
    try std.testing.expectEqualStrings("1lo1ab2c3d4", redditId("https://www.reddit.com/r/aww/comments/1lo1ab2c3d4/some_title/").?);
    try std.testing.expectEqualStrings("abc", redditId("https://redd.it/abc").?);
    try std.testing.expectEqualStrings("a1b2c3d4-uuid", rutubeId("https://rutube.ru/video/a1b2c3d4-uuid/").?);
    try std.testing.expectEqualStrings("755123456789", tumblrId("https://www.tumblr.com/blogname/755123456789").?);
    try std.testing.expectEqualStrings("789012", ngId("https://www.newgrounds.com/portal/view/789012").?);
}

test "bsky and vk ids are parsed from their link shapes" {
    const b = bskyIds("https://bsky.app/profile/alice.bsky.social/post/3kabc123xyz").?;
    try std.testing.expectEqualStrings("alice.bsky.social", b.user);
    try std.testing.expectEqualStrings("3kabc123xyz", b.post);
    try std.testing.expect(bskyIds("https://bsky.app/profile/alice") == null);
    try std.testing.expectEqualStrings("-1_456", vkIds("https://vk.com/video-1_456").?);
    try std.testing.expectEqualStrings("123_789_abcKEY", vkIds("https://vk.com/video123_789_abcKEY?list=1").?);
}

test "ok height names map to their pixel counts" {
    try std.testing.expectEqual(@as(u32, 1080), okHeightFromName("full"));
    try std.testing.expectEqual(@as(u32, 2160), okHeightFromName("ultra"));
    try std.testing.expectEqual(@as(u32, 240), okHeightFromName("lowest"));
    try std.testing.expectEqual(@as(u32, 0), okHeightFromName("nothing"));
}

test "tiktok playAddr is read from the rehydration blob, and is empty for a photo post" {
    // A video post: the rehydration blob holds `playAddr`, an escaped URL.
    const video_blob =
        \\<script id="__UNIVERSAL_DATA_FOR_REHYDRATION__" type="application/json">
        \\{"__DEFAULT_SCOPE__":{"webapp.video-detail":{"itemInfo":{"itemStruct":{"video":{"playAddr":"https:\/\/v16-webapp.tiktok.com\/abc\/video.mp4?a=1&b=2"}}}}}}
        \\</script>
    ;
    const u = try tiktokPlayAddr(std.testing.allocator, video_blob);
    defer std.testing.allocator.free(u);
    try std.testing.expectEqualStrings("https://v16-webapp.tiktok.com/abc/video.mp4?a=1&b=2", u);

    // A photo post: no playAddr.
    const photo_blob = "{\"itemStruct\":{\"imagePost\":{\"images\":[]}}}";
    const e = try tiktokPlayAddr(std.testing.allocator, photo_blob);
    defer std.testing.allocator.free(e);
    try std.testing.expectEqualStrings("", e);
}

test "ok metadata's best mp4 url is picked by name" {
    // A trimmed `flashvars.metadata`, already unescaped one level.
    const meta =
        \\{"videos":[
        \\{"name":"mobile","url":"https://vd1.mycdn.me/low.mp4","height":144},
        \\{"name":"full","url":"https://vd1.mycdn.me/full.mp4","height":1080},
        \\{"name":"hd","url":"https://vd1.mycdn.me/hd.mp4","height":720}
        \\]}
    ;
    const pick = okBestMp4(meta);
    try std.testing.expectEqual(@as(u32, 1080), pick.height);
    try std.testing.expectEqualStrings("https://vd1.mycdn.me/full.mp4", pick.url);
}

test "reddit fallback_url splits into video and companion audio" {
    var a_buf: [600]u8 = undefined;
    // DASH video: audio sits at `<prefix>audio`.
    const dash = "https://v.redd.it/abc123/DASH_720.mp4?source=fallback";
    const p1 = redditParts(dash, &a_buf);
    try std.testing.expectEqualStrings("https://v.redd.it/abc123/DASH_720.mp4", p1.video);
    try std.testing.expectEqualStrings("https://v.redd.it/abc123/audio", p1.audio);

    // A plain `.mp4`: audio is `<base>_audio.mp4`.
    var a2: [600]u8 = undefined;
    const plain = "https://v.redd.it/xyz/video.mp4?x=1";
    const p2 = redditParts(plain, &a2);
    try std.testing.expectEqualStrings("https://v.redd.it/xyz/video.mp4", p2.video);
    try std.testing.expectEqualStrings("https://v.redd.it/xyz/video_audio.mp4", p2.audio);
}
