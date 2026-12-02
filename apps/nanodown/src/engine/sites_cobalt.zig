//! Video readers ported from cobalt's `api/src/processing/services`: Loom,
//! Newgrounds, VK, OK.ru, Rutube and Snapchat.
const std = @import("std");
const nanoui = @import("nanoui");
const media = @import("../model/media.zig");
const http = @import("http.zig");
const pg = @import("page.zig");
const extract = @import("extract.zig");

const httpz = http;
const fetch = extract.fetch;
const shared = @import("sites_shared.zig");
const addVideo = shared.addVideo;
const envOr = shared.envOr;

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

test "ok height names map to their pixel counts" {
    try std.testing.expectEqual(@as(u32, 1080), okHeightFromName("full"));
    try std.testing.expectEqual(@as(u32, 2160), okHeightFromName("ultra"));
    try std.testing.expectEqual(@as(u32, 240), okHeightFromName("lowest"));
    try std.testing.expectEqual(@as(u32, 0), okHeightFromName("nothing"));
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

test "loom, newgrounds, rutube and vk ids are read from links" {
    try std.testing.expectEqualStrings("abc123XYZ", loomId("https://www.loom.com/share/abc123XYZ").?);
    try std.testing.expectEqualStrings("789012", ngId("https://www.newgrounds.com/portal/view/789012").?);
    try std.testing.expectEqualStrings("a1b2c3d4-uuid", rutubeId("https://rutube.ru/video/a1b2c3d4-uuid/").?);
    try std.testing.expectEqualStrings("-1_456", vkIds("https://vk.com/video-1_456").?);
    try std.testing.expectEqualStrings("123_789_abcKEY", vkIds("https://vk.com/video123_789_abcKEY?list=1").?);
}
