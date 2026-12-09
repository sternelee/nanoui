//! What a herdr host answers, without the framing: the JSON that goes back for
//! a hello, a listing, a stat, a keeper probe. Two callers share it — the
//! reference host (`host_ref.zig`, speaking frames over stdin and stdout) and
//! the app's own machine (`live.zig`, calling in process, with no SSH in the
//! way) — so the two can never drift apart.

const std = @import("std");
const Io = std.Io;

pub const Ops = struct {
    io: Io,
    gpa: std.mem.Allocator,
    version: []const u8 = "0.1.0-ref",
    os: []const u8 = @tagName(@import("builtin").os.tag),
    /// The home directory this host lists by default, and names in its hello.
    home: []const u8 = "/",

    /// The first frame of the protocol. `herdr` is false here: this host has no
    /// socket to a running herdr, and saying so is better than pretending.
    pub fn hello(o: Ops) ![]u8 {
        return std.fmt.allocPrint(o.gpa,
            \\{{"proto":1,"host":{{"version":"{s}","os":"{s}","home":"{s}"}},"services":{{"fs":{{"ok":true}},"keeper":{{"ok":true}},"herdr":{{"ok":false,"why":"no herdr socket here"}}}}}}
        , .{ o.version, o.os, o.home });
    }

    /// `fs.list`: the names in a directory, and what each one is.
    pub fn list(o: Ops, path: []const u8, limit: usize) ![]u8 {
        var dir = Io.Dir.cwd().openDir(o.io, path, .{ .iterate = true }) catch |err|
            return o.failure(@errorName(err), "not_found");
        defer dir.close(o.io);

        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(o.gpa);
        try out.appendSlice(o.gpa, "{\"entries\":[");
        var first = true;
        var seen: usize = 0;
        var it = dir.iterate();
        while (try it.next(o.io)) |entry| {
            if (limit != 0 and seen >= limit) break;
            if (!first) try out.append(o.gpa, ',');
            first = false;
            seen += 1;
            try out.appendSlice(o.gpa, "{\"name\":");
            try appendString(&out, o.gpa, entry.name);
            const kind: []const u8 = switch (entry.kind) {
                .directory => "dir",
                .file => "file",
                .sym_link => "link",
                else => "other",
            };
            try out.print(o.gpa, ",\"type\":\"{s}\"}}", .{kind});
        }
        try out.appendSlice(o.gpa, "]}");
        return out.toOwnedSlice(o.gpa);
    }

    /// `fs.stat`: whether a path is there, and what it is.
    pub fn stat(o: Ops, path: []const u8) ![]u8 {
        const st = Io.Dir.cwd().statFile(o.io, path, .{}) catch |err|
            return o.failure(@errorName(err), "not_found");
        const kind: []const u8 = switch (st.kind) {
            .directory => "dir",
            .file => "file",
            .sym_link => "link",
            else => "other",
        };
        return std.fmt.allocPrint(o.gpa, "{{\"type\":\"{s}\",\"size\":{d},\"mtime\":{d}}}", .{ kind, st.size, st.mtime });
    }

    /// `keeper.probe`: the routes (sessions) that survive a dropped link. This
    /// host keeps none; the real one answers from its keeper socket.
    pub fn keeperProbe(o: Ops) ![]u8 {
        return o.gpa.dupe(u8, "{\"routes\":[]}");
    }

    pub fn keeperList(o: Ops) ![]u8 {
        return o.gpa.dupe(u8, "[]");
    }

    /// One call, by name. Every answer is JSON, including the errors.
    pub fn call(o: Ops, svc: []const u8, method: []const u8, args: []const u8) ![]u8 {
        if (std.mem.eql(u8, svc, "fs")) {
            var path_buf: [1024]u8 = undefined;
            const path = pathArg(args, &path_buf) catch ".";
            if (std.mem.eql(u8, method, "list")) return o.list(if (path.len != 0) path else o.home, 0);
            if (std.mem.eql(u8, method, "stat")) return o.stat(if (path.len != 0) path else o.home);
            return o.failure("fs has list and stat", "unknown_method");
        }
        if (std.mem.eql(u8, svc, "keeper")) {
            if (std.mem.eql(u8, method, "probe")) return o.keeperProbe();
            if (std.mem.eql(u8, method, "list")) return o.keeperList();
            return o.failure("keeper has probe and list here", "unknown_method");
        }
        return o.failure("this host serves fs and keeper", "unknown_service");
    }

    /// The protocol's error shape, as a result on the calling stream.
    pub fn failure(o: Ops, message: []const u8, code: []const u8) ![]u8 {
        return std.fmt.allocPrint(o.gpa, "{{\"error\":{{\"code\":\"{s}\",\"message\":\"{s}\",\"retryable\":false}}}}", .{ code, message });
    }

    /// Reads `args.path` from a call's arguments, or "" for the home directory.
    pub fn pathArg(args: []const u8, buf: []u8) ![]const u8 {
        if (args.len == 0) return "";
        var parsed = std.json.parseFromSlice(std.json.Value, std.heap.page_allocator, args, .{}) catch return "";
        defer parsed.deinit();
        if (parsed.value != .object) return "";
        const p = parsed.value.object.get("path") orelse return "";
        if (p != .string) return "";
        if (p.string.len >= buf.len) return error.TooLong;
        @memcpy(buf[0..p.string.len], p.string);
        return buf[0..p.string.len];
    }
};

fn appendString(out: *std.ArrayList(u8), gpa: std.mem.Allocator, text: []const u8) !void {
    try out.append(gpa, '"');
    for (text) |ch| switch (ch) {
        '"' => try out.appendSlice(gpa, "\\\""),
        '\\' => try out.appendSlice(gpa, "\\\\"),
        '\n' => try out.appendSlice(gpa, "\\n"),
        '\r' => try out.appendSlice(gpa, "\\r"),
        '\t' => try out.appendSlice(gpa, "\\t"),
        else => if (ch < 0x20) {
            try out.print(gpa, "\\u{X:0>4}", .{ch});
        } else try out.append(gpa, ch),
    };
    try out.append(gpa, '"');
}

test "a call is answered with the protocol's shape" {
    const gpa = std.testing.allocator;
    const ops: Ops = .{ .io = std.testing.io, .gpa = gpa, .home = "." };
    const hello = try ops.hello();
    defer gpa.free(hello);
    try std.testing.expect(std.mem.indexOf(u8, hello, "\"proto\":1") != null);

    const list = try ops.list(".", 3);
    defer gpa.free(list);
    try std.testing.expect(std.mem.indexOf(u8, list, "\"entries\":[") != null);

    const missing = try ops.call("fs", "stat", "{\"path\":\"/nope/never/here\"}");
    defer gpa.free(missing);
    try std.testing.expect(std.mem.indexOf(u8, missing, "not_found") != null);

    const unknown = try ops.call("nope", "x", "");
    defer gpa.free(unknown);
    try std.testing.expect(std.mem.indexOf(u8, unknown, "unknown_service") != null);
}
