//! Audio services: Mixcloud's XORed GraphQL answer.
const std = @import("std");
const nanoui = @import("nanoui");
const media = @import("../model/media.zig");
const http = @import("http.zig");
const pg = @import("page.zig");

const httpz = http;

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

test "mixcloud xor key decodes an hls url" {
    const enc = "ITItPyZtbmE1OyxrLDssKj87JjBhJCo5fzIsJzE9K2A8KDx4YilgJ2t2fXdiKSphJWEtZSV6a216NGNsd203LGglY21+MmVnZn5zIWR8JGYia39hd3sgLG4oYS1xJXV/e3gsfXV6dSwxaS13YHg0ZnV8ZWAsdWxjbXsYeH05eyZrISItOiEwYCchMCE3eSN/Onk=";
    const dec = try decodeMixcloud(std.testing.allocator, enc);
    defer std.testing.allocator.free(dec);
    try std.testing.expect(std.mem.startsWith(u8, dec, "https://aod.mixcloud.com/secure/hls/"));
    try std.testing.expect(std.mem.endsWith(u8, dec, ".m3u8"));
}
