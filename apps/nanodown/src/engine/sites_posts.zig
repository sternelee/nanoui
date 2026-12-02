//! Post and social readers: the media URL sits in a JSON blob, a GraphQL
//! answer, or a preload tag rather than in a `<video>` element.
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
    // X hands back two shapes: a per-quality `pl/avc1/<w>x<h>/<id>.m3u8` that
    // carries picture only, and a `pl/<id>.m3u8` master whose `EXT-X-MEDIA`
    // names the audio tracks. The master is the one that plays with sound,
    // so it is taken first and the picture-only playlists are dropped.
    var master: ?[]const u8 = null;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, body, i, "https://video.twimg.com/")) |at| {
        var end = at;
        while (end < body.len and body[end] != '"' and body[end] != '\\' and body[end] != ' ') : (end += 1) {}
        const u = body[at..end];
        i = end;
        if (std.mem.indexOf(u8, u, ".m3u8") == null) continue;
        // `pl/<id>.m3u8` is the master; `pl/avc1/...` and `pl/mp4a/...` are
        // one rendition of it.
        if (std.mem.indexOf(u8, u, "/pl/avc1/") != null) continue;
        if (std.mem.indexOf(u8, u, "/pl/mp4a/") != null) continue;
        if (std.mem.indexOf(u8, u, "/pl/") != null) {
            master = u;
            break;
        }
    }
    if (master) |m| {
        try out.append(gpa, .{
            .id = try gpa.dupe(u8, "hls"),
            .label = try gpa.dupe(u8, "Auto"),
            .ext = try gpa.dupe(u8, "mp4"),
            .manifest = .{ .hls = try gpa.dupe(u8, m) },
            .kind = .video,
        });
    }

    i = 0;
    while (std.mem.indexOfPos(u8, body, i, "https://video.twimg.com/")) |at| {
        var end = at;
        while (end < body.len and body[end] != '"' and body[end] != '\\' and body[end] != ' ') : (end += 1) {}
        const u = body[at..end];
        i = end;
        if (std.mem.indexOf(u8, u, ".mp4") == null and std.mem.indexOf(u8, u, ".m3u8") == null) continue;
        // The master already covers every picture-only playlist.
        if (master != null and std.mem.indexOf(u8, u, ".m3u8") != null) continue;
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

test "youtube and x ids are parsed from standard links" {
    try std.testing.expectEqualStrings("dQw4w9WgXcQ", youtubeId("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=5s").?);
    try std.testing.expectEqualStrings("dQw4w9WgXcQ", youtubeId("https://youtu.be/dQw4w9WgXcQ?si=1").?);
    try std.testing.expectEqualStrings("2120912865658077388", xStatusId("https://x.com/handsher_NGU/status/2120912865658077388").?);
}

test "tiktok, loom, reddit, rutube, tumblr, newgrounds ids are read from links" {
    try std.testing.expectEqualStrings("7231234567890123456", tiktokPostId("https://www.tiktok.com/@user/video/7231234567890123456?is_from_webapp=1").?);
    try std.testing.expect(tiktokPostId("https://www.tiktok.com/@user") == null);
    try std.testing.expectEqualStrings("1lo1ab2c3d4", redditId("https://www.reddit.com/r/aww/comments/1lo1ab2c3d4/some_title/").?);
    try std.testing.expectEqualStrings("abc", redditId("https://redd.it/abc").?);
    try std.testing.expectEqualStrings("755123456789", tumblrId("https://www.tumblr.com/blogname/755123456789").?);
}

test "bsky and vk ids are parsed from their link shapes" {
    const b = bskyIds("https://bsky.app/profile/alice.bsky.social/post/3kabc123xyz").?;
    try std.testing.expectEqualStrings("alice.bsky.social", b.user);
    try std.testing.expectEqualStrings("3kabc123xyz", b.post);
    try std.testing.expect(bskyIds("https://bsky.app/profile/alice") == null);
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

test "x's master playlist is taken, and its picture-only playlists are not" {
    // The shape X returns: a master `pl/<id>.m3u8`, a per-quality
    // `pl/avc1/<w>x<h>/<id>.m3u8`, and the plain MP4s.
    const body =
        \\{"video_info":{"variants":[
        \\{"content_type":"application/x-mpegURL","url":"https://video.twimg.com/amplify_video/1/pl/abc123.m3u8?tag=29"},
        \\{"content_type":"video/mp4","url":"https://video.twimg.com/amplify_video/1/vid/avc1/480x836/a.mp4?tag=29"},
        \\{"content_type":"application/x-mpegURL","url":"https://video.twimg.com/amplify_video/1/pl/avc1/480x836/b.m3u8"}
        \\]}}
    ;
    var out: std.ArrayList(media.Format) = .empty;
    defer {
        for (out.items) |f| {
            std.testing.allocator.free(f.id);
            std.testing.allocator.free(f.label);
            std.testing.allocator.free(f.ext);
            std.testing.allocator.free(f.url);
            std.testing.allocator.free(f.codec);
            if (f.manifest) |m| switch (m) {
                .hls => |h| std.testing.allocator.free(h),
                .dash => |d| std.testing.allocator.free(d),
            };
        }
        out.deinit(std.testing.allocator);
    }
    try collectXVariants(std.testing.allocator, body, &out);
    // The master, and the one plain MP4. The picture-only playlist is gone.
    try std.testing.expectEqual(@as(usize, 2), out.items.len);
    const first = out.items[0].manifest.?.hls;
    try std.testing.expectEqualStrings("https://video.twimg.com/amplify_video/1/pl/abc123.m3u8?tag=29", first);
    try std.testing.expectEqualStrings("https://video.twimg.com/amplify_video/1/vid/avc1/480x836/a.mp4?tag=29", out.items[1].url);
}
