//! A herdr host, small enough to read: the same frames the app speaks
//! (`host_wire.zig`) over stdin and stdout, answering the parts of the
//! protocol a phone needs to see a machine — the files it may open, the
//! agents it could start — and nothing that writes.
//!
//! The real host is a Rust program the upstream app installs on each machine.
//! This one exists so the connection can be built and proven end to end
//! without it: `herdr-host-ref serve` on stdin/stdout is a host.

const std = @import("std");
const Io = std.Io;
const wire = @import("net/host_wire.zig");
const host_ops = @import("net/host_ops.zig");
const ssh_wire = @import("net/ssh_wire.zig");

const version = "0.1.0-ref";

/// The process's Io, kept once so the service functions can reach the disk.
var the_io: Io = undefined;

/// This host's home directory: the place `fs.list` starts from and the name in
/// the hello. Kept once, out of the frame arena, because it outlives frames.
var the_home: []const u8 = "/";

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const io = init.io;
    the_io = io;
    the_home = std.process.Environ.getAlloc(init.minimal.environ, gpa, "HOME") catch "/";

    var in_buf: [16 * 1024]u8 = undefined;
    var out_buf: [16 * 1024]u8 = undefined;
    var stdin = std.Io.File.stdin().reader(io, &in_buf);
    var stdout = std.Io.File.stdout().writer(io, &out_buf);
    const w = &stdout.interface;
    const r = &stdin.interface;

    // The banner first: the far end throws away everything before it.
    try w.writeAll(wire.magic);
    try w.flush();

    var hello_done = false;
    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(gpa);

    while (true) {
        var head: [wire.header_len]u8 = undefined;
        r.readSliceAll(&head) catch return;
        const h = wire.parseHeader(&head);
        if (h.payload_len > wire.max_payload) return error.FrameTooLarge;
        body.clearRetainingCapacity();
        try body.resize(gpa, h.payload_len);
        if (h.payload_len != 0) try r.readSliceAll(body.items);

        switch (h.code()) {
            wire.kind.hello => {
                if (hello_done) return error.BadHello;
                hello_done = true;
                const hello = try ops(gpa).hello();
                defer gpa.free(hello);
                try reply(w, gpa, wire.kind.hello, 0, hello);
            },
            wire.kind.open => try open(w, gpa, h.stream, body.items),
            wire.kind.end => {}, // a call ends when it ends; nothing to answer
            wire.kind.reset => {},
            else => try reply(w, gpa, wire.kind.reset, h.stream, "{\"code\":\"bad_request\",\"message\":\"unexpected frame\"}"),
        }
    }
}

fn reply(w: *Io.Writer, gpa: std.mem.Allocator, k: u8, stream: u32, payload: []const u8) !void {
    _ = gpa;
    var head: [wire.header_len]u8 = undefined;
    wire.writeHeader(&head, k, stream, payload.len);
    try w.writeAll(&head);
    try w.writeAll(payload);
    try w.flush();
}

fn ops(gpa: std.mem.Allocator) host_ops.Ops {
    return .{ .io = the_io, .gpa = gpa, .version = version, .home = the_home };
}

fn open(w: *Io.Writer, gpa: std.mem.Allocator, stream: u32, payload: []const u8) !void {
    const parsed = std.json.parseFromSlice(std.json.Value, gpa, payload, .{}) catch {
        return reply(w, gpa, wire.kind.end, stream, "{\"error\":{\"code\":\"bad_request\",\"message\":\"not json\",\"retryable\":false}}");
    };
    defer parsed.deinit();
    const obj = parsed.value.object;
    const svc = obj.get("svc") orelse return fail(w, gpa, stream, "bad_request", "no service");
    const method = obj.get("method") orelse return fail(w, gpa, stream, "bad_request", "no method");
    const args = obj.get("args") orelse std.json.Value{ .null = {} };

    if (std.mem.eql(u8, svc.string, "fs")) {
        if (std.mem.eql(u8, method.string, "list")) return list(w, gpa, stream, args);
        if (std.mem.eql(u8, method.string, "stat")) return stat(w, gpa, stream, args);
        return fail(w, gpa, stream, "unknown_method", "fs has list and stat");
    }
    if (std.mem.eql(u8, svc.string, "keeper")) {
        if (std.mem.eql(u8, method.string, "probe"))
            return reply(w, gpa, wire.kind.end, stream, "{\"routes\":[]}");
        if (std.mem.eql(u8, method.string, "list"))
            return reply(w, gpa, wire.kind.end, stream, "[]");
        return fail(w, gpa, stream, "unknown_method", "keeper has probe and list here");
    }
    return fail(w, gpa, stream, "unknown_service", "this host serves fs and keeper");
}

fn pathOf(args: std.json.Value, buf: []u8) ![]const u8 {
    if (args == .object) {
        if (args.object.get("path")) |p| {
            if (p == .string) return bufPrintZ(buf, p.string);
        }
    }
    return bufPrintZ(buf, ".");
}

fn bufPrintZ(buf: []u8, text: []const u8) ![]const u8 {
    if (text.len >= buf.len) return error.TooLong;
    @memcpy(buf[0..text.len], text);
    return buf[0..text.len];
}

fn list(w: *Io.Writer, gpa: std.mem.Allocator, stream: u32, args: std.json.Value) !void {
    var path_buf: [1024]u8 = undefined;
    const path = pathOf(args, &path_buf) catch return fail(w, gpa, stream, "bad_request", "path too long");
    const answer = ops(gpa).list(path, 0) catch |err|
        return fail(w, gpa, stream, "not_found", @errorName(err));
    defer gpa.free(answer);
    try reply(w, gpa, wire.kind.end, stream, answer);
}

fn stat(w: *Io.Writer, gpa: std.mem.Allocator, stream: u32, args: std.json.Value) !void {
    var path_buf: [1024]u8 = undefined;
    const path = pathOf(args, &path_buf) catch return fail(w, gpa, stream, "bad_request", "path too long");
    const answer = ops(gpa).stat(path) catch |err|
        return fail(w, gpa, stream, "not_found", @errorName(err));
    defer gpa.free(answer);
    try reply(w, gpa, wire.kind.end, stream, answer);
}

fn fail(w: *Io.Writer, gpa: std.mem.Allocator, stream: u32, code: []const u8, message: []const u8) !void {
    const answer = try ops(gpa).failure(message, code);
    defer gpa.free(answer);
    try reply(w, gpa, wire.kind.end, stream, answer);
}

/// JSON strings quote their quotes and backslashes; a file name may hold both.
pub fn appendJsonString(out: *std.ArrayList(u8), gpa: std.mem.Allocator, text: []const u8) !void {
    try out.append(gpa, '"');
    for (text) |byte| switch (byte) {
        '"' => try out.appendSlice(gpa, "\\\""),
        '\\' => try out.appendSlice(gpa, "\\\\"),
        '\n' => try out.appendSlice(gpa, "\\n"),
        '\t' => try out.appendSlice(gpa, "\\t"),
        else => {
            if (byte < 0x20) {
                try out.print(gpa, "\\u{x:0>4}", .{byte});
            } else try out.append(gpa, byte);
        },
    };
    try out.append(gpa, '"');
}

test "a file name is quoted so the far end parses it" {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(std.testing.allocator);
    try appendJsonString(&out, std.testing.allocator, "a \"b\" \\c\nd");
    try std.testing.expectEqualStrings("\"a \\\"b\\\" \\\\c\\nd\"", out.items);
    const parsed = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, out.items, .{});
    defer parsed.deinit();
    try std.testing.expectEqualStrings("a \"b\" \\c\nd", parsed.value.string);
}
