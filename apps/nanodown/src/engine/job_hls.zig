//! HLS: a playlist read into segments, fetched in order, and — when the
//! master keeps its sound in an `EXT-X-MEDIA` rendition, as X does — the
//! audio track fetched beside it and the two joined into one file.
const std = @import("std");
const nanoui = @import("nanoui");
const hls = @import("hls.zig");
const http = @import("http.zig");
const job = @import("job.zig");

const httpz = http;
const Spec = job.Spec;
const Shared = job.Shared;
const fetchText = job.fetchText;
const openPartFresh = job.openPartFresh;
const finishFile = job.finishFile;
const join = job.join;

/// HLS: read the playlist, fetch each segment in order, append. A master
/// that keeps its sound in an `EXT-X-MEDIA` rendition (X does) is fetched
/// twice and joined, or the file would play silent.
pub fn runHls(spec: Spec, shared: *Shared, manifest_url: []const u8, ext: []const u8) void {
    const gpa = spec.gpa;
    var r = fetchText(gpa, manifest_url, spec.referer) orelse return shared.fail("the playlist did not load");
    defer r.deinit();
    var p = hls.parse(gpa, manifest_url, r.body()) catch return shared.fail("the playlist could not be read");
    defer p.deinit(gpa);

    // A master playlist: take the variant that matches the chosen quality.
    var media_url = manifest_url;
    var owned_media: ?[]const u8 = null;
    defer if (owned_media) |o| gpa.free(o);
    // The audio rendition the chosen variant names, when the master keeps
    // its sound apart from its video.
    var audio_url: ?[]const u8 = null;
    defer if (audio_url) |a| gpa.free(a);
    if (p.isMaster()) {
        var best: ?hls.Variant = null;
        for (p.variants.items) |v| {
            if (spec.format.height > 0 and v.height > spec.format.height) continue;
            if (best == null or v.height > best.?.height) best = v;
        }
        if (best) |v| {
            // The rendition's URL belongs to `p`, which is freed below.
            if (p.audioRendition(v.audio_group)) |a| audio_url = gpa.dupe(u8, a.url) catch return shared.fail("out of memory");
            owned_media = gpa.dupe(u8, v.url) catch return shared.fail("out of memory");
            media_url = owned_media.?;
            var r2 = fetchText(gpa, media_url, manifest_url) orelse return shared.fail("the stream's playlist did not load");
            defer r2.deinit();
            p.deinit(gpa);
            p = hls.parse(gpa, media_url, r2.body()) catch return shared.fail("the stream's playlist could not be read");
        }
    }
    if (p.isDrm()) return shared.fail("DRM-protected, so its samples cannot be decrypted");
    if (p.segments.items.len == 0) return shared.fail("the stream has no segments");

    shared.stage.store(@intFromEnum(Shared.Stage.downloading), .release);
    const part = std.fmt.allocPrint(gpa, "{s}.part", .{spec.dest}) catch return shared.fail("out of memory");
    defer gpa.free(part);
    if (!fetchPlaylist(gpa, shared, &p, media_url, part)) return;

    // Sound kept as a rendition of its own: fetched beside the video, and
    // the two joined. Without it the file is a silent picture.
    if (audio_url) |au| {
        var ap = readPlaylist(gpa, au, spec.referer) orelse return shared.fail("the audio track's playlist did not load");
        defer ap.deinit(gpa);
        if (ap.isDrm()) return shared.fail("the audio track is DRM-protected");
        if (ap.segments.items.len == 0) return shared.fail("the audio track has no segments");
        const a_part = std.fmt.allocPrint(gpa, "{s}.a.part", .{spec.dest}) catch return shared.fail("out of memory");
        defer gpa.free(a_part);
        if (!fetchPlaylist(gpa, shared, &ap, au, a_part)) return;

        shared.stage.store(@intFromEnum(Shared.Stage.merging), .release);
        const out_ext = if (std.mem.eql(u8, ext, "mp4") or std.mem.eql(u8, ext, "mov")) ext else "mp4";
        const final = if (std.mem.endsWith(u8, spec.dest, out_ext))
            gpa.dupe(u8, spec.dest) catch return shared.fail("out of memory")
        else
            std.fmt.allocPrint(gpa, "{s}.{s}", .{ spec.dest, out_ext }) catch return shared.fail("out of memory");
        defer gpa.free(final);
        join(gpa, part, a_part, final, spec.tags) catch return shared.fail("could not join the video and audio");
        const cwd = std.Io.Dir.cwd();
        cwd.deleteFile(httpz.io(), part) catch {};
        cwd.deleteFile(httpz.io(), a_part) catch {};
        shared.succeed(final);
        return;
    }

    shared.stage.store(@intFromEnum(Shared.Stage.writing), .release);
    // A playlist of MPEG-TS segments is one TS file, whatever the settings
    // asked for: naming it `.mp4` would be a lie a player has to guess at.
    const real = if (p.isTs()) "ts" else ext;
    finishFile(gpa, spec, part, real, shared) catch shared.fail("could not finish the file");
}

/// Reads a media playlist, following a master to its best variant.
fn readPlaylist(gpa: std.mem.Allocator, url: []const u8, referer: []const u8) ?hls.Playlist {
    var r = fetchText(gpa, url, referer) orelse return null;
    defer r.deinit();
    var p = hls.parse(gpa, url, r.body()) catch return null;
    if (!p.isMaster()) return p;
    // A master of its own (an audio-only one): take its first variant.
    var best: ?hls.Variant = null;
    for (p.variants.items) |v| {
        if (best == null or v.bandwidth > best.?.bandwidth) best = v;
    }
    const v = best orelse {
        p.deinit(gpa);
        return null;
    };
    var r2 = fetchText(gpa, v.url, url) orelse {
        p.deinit(gpa);
        return null;
    };
    defer r2.deinit();
    p.deinit(gpa);
    return hls.parse(gpa, v.url, r2.body()) catch null;
}

/// Writes one playlist's init and segments into `path`, counting the bytes
/// into the shared progress. False when the fetch failed.
fn fetchPlaylist(gpa: std.mem.Allocator, shared: *Shared, p: *const hls.Playlist, media_url: []const u8, path: []const u8) bool {
    var part_file = openPartFresh(path) orelse {
        shared.fail("could not open the file to write");
        return false;
    };
    defer part_file.close();

    // The init segment an fMP4 needs comes first.
    if (p.init.len > 0) {
        if (fetchText(gpa, p.init, media_url)) |got| {
            var init = got;
            defer init.deinit();
            part_file.write(init.body()) catch {
                shared.fail("could not write the file");
                return false;
            };
            _ = shared.done.fetchAdd(init.body().len, .monotonic);
        }
    }

    // The whole is the sum of what the segments say they are.
    var total: u64 = 0;
    for (p.segments.items) |s| {
        if (s.range) |rr| total += rr[1] - rr[0] + 1;
    }
    if (total > 0) {
        _ = shared.total.fetchAdd(total, .monotonic);
    } else {
        // No sizes in the playlist: the count of segments is the progress
        // there is, and it is a real one.
        _ = shared.segs_total.fetchAdd(@intCast(p.segments.items.len), .monotonic);
    }

    for (p.segments.items) |seg| {
        if (shared.stop.load(.acquire)) {
            shared.fail("stopped");
            return false;
        }
        var headers = [_]nanoui.http.Header{
            httpz.user_agent,
            .{ .name = "Accept", .value = "*/*" },
            .{ .name = "Range", .value = "" },
        };
        var n: usize = 2;
        var range_buf: [48]u8 = undefined;
        if (seg.range) |rr| {
            headers[2] = .{ .name = "Range", .value = std.fmt.bufPrint(&range_buf, "bytes={d}-{d}", .{ rr[0], rr[1] }) catch "*/*" };
            n = 3;
        }
        var resp = httpz.send(gpa, .{ .url = seg.url, .headers = headers[0..n], .timeout = 30 });
        defer resp.deinit();
        if (resp.status() != 200 and resp.status() != 206) {
            shared.fail("a segment did not arrive");
            return false;
        }
        part_file.write(resp.body()) catch {
            shared.fail("could not write the file");
            return false;
        };
        _ = shared.done.fetchAdd(resp.body().len, .monotonic);
        // A playlist that does not say its sizes: the total grows with it,
        // and the segment count is what says how far along it is.
        if (total == 0) {
            _ = shared.total.fetchAdd(resp.body().len, .monotonic);
            _ = shared.segs_done.fetchAdd(1, .monotonic);
        }
    }
    // Closed before it is renamed or read: a file still open can carry only
    // what it has flushed.
    part_file.close();
    return true;
}
