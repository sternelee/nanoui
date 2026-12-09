//! A `herdr-host serve` session on the far end of an SSH channel: the banner,
//! the exchange of hellos, and calls that come back as JSON.
//!
//! The host is a short-lived program on the machine — started by the same
//! channel it answers on, gone when the channel closes — so a link that drops
//! is a host that has stopped, not a host to reinstall.

const std = @import("std");
const ssh = @import("ssh.zig");
const wire = @import("host_wire.zig");

pub const proto: u32 = 1;
pub const name = "herdr-mobile";
pub const version = "0.1.0";

pub const Error = error{
    HostMissing,
    BadHello,
    LinkLost,
    ProtoMismatch,
    HostFailed,
    BadResult,
    OutOfStreams,
};

pub const Client = struct {
    gpa: std.mem.Allocator,
    ssh: *ssh.Client,
    frames: std.ArrayList(u8),
    /// The host's hello, kept for what it says about the machine.
    hello: []u8,
    next_stream: u32 = 1,
    /// Why the last call failed, as the host words it: the frame it sent and,
    /// pulled out of it, the sentence to show.
    last_error: [512]u8 = undefined,
    last_error_len: usize = 0,
    message_buf: [256]u8 = undefined,
    message_len: usize = 0,

    /// Execs the host on `host` and shakes hands with it. The command is the
    /// one the reference client runs, by version, out of the machine's home.
    pub fn connect(
        gpa: std.mem.Allocator,
        io: std.Io,
        host: []const u8,
        cfg: ssh.Config,
        host_command: []const u8,
    ) !*Client {
        const link = try ssh.Client.exec(gpa, io, host, cfg, host_command);

        var hello_buf: [256]u8 = undefined;
        const hello = std.fmt.bufPrint(&hello_buf, "{{\"proto\":{d},\"name\":\"{s}\",\"version\":\"{s}\"}}", .{ proto, name, version }) catch
            return error.BadHello;

        wire.readBanner(link) catch |err| {
            // Exit 65 is the host saying its helper is not installed here.
            link.deinit();
            if (link.channel.stderr_len != 0 and std.mem.indexOf(u8, link.channel.stderr(), "not found") != null)
                return Error.HostMissing;
            return switch (err) {
                error.LinkLost => Error.LinkLost,
                else => Error.HostMissing,
            };
        };

        try wire.send(link, wire.kind.hello, 0, hello);
        var frames: std.ArrayList(u8) = .empty;
        errdefer frames.deinit(gpa);
        const first = try wire.receive(link, &frames);
        if (first.code() != wire.kind.hello) return Error.BadHello;
        try checkHello(first.payload);

        const self = try gpa.create(Client);
        self.* = .{
            .gpa = gpa,
            .ssh = link,
            .frames = frames,
            .hello = try gpa.dupe(u8, first.payload),
        };
        return self;
    }

    pub fn deinit(self: *Client) void {
        self.frames.deinit(self.gpa);
        self.gpa.free(self.hello);
        self.ssh.deinit();
        self.gpa.destroy(self);
    }

    /// One request, one answer: open, send, read the end.
    pub fn call(self: *Client, service: []const u8, method: []const u8, args_json: []const u8) !std.json.Parsed(std.json.Value) {
        if (self.next_stream > 2 * wire.max_streams) return Error.OutOfStreams;
        const stream = self.next_stream;
        self.next_stream += 2;

        var open_buf: [512]u8 = undefined;
        const open = std.fmt.bufPrint(&open_buf, "{{\"svc\":\"{s}\",\"method\":\"{s}\",\"args\":{s},\"zctx\":null}}", .{ service, method, args_json }) catch
            return Error.BadResult;
        try wire.send(self.ssh, wire.kind.open, stream, open);
        try wire.send(self.ssh, wire.kind.end, stream, "{}");

        while (true) {
            const frame = try wire.receive(self.ssh, &self.frames);
            if (frame.stream != stream) continue;
            switch (frame.code()) {
                wire.kind.end => {
                    if (wire.endKind(frame.payload) == .failure) {
                        self.remember(frame.payload);
                        return Error.HostFailed;
                    }
                    return std.json.parseFromSlice(std.json.Value, self.gpa, frame.payload, .{}) catch
                        return Error.BadResult;
                },
                // A call carries no data; a host that sends some is a host we
                // do not understand, so the stream is reset rather than read.
                wire.kind.data => {
                    try wire.send(self.ssh, wire.kind.reset, stream, "{\"code\":\"bad_request\",\"message\":\"data on a call\"}");
                    return Error.BadResult;
                },
                wire.kind.reset => {
                    self.remember(frame.payload);
                    return Error.HostFailed;
                },
                else => continue,
            }
        }
    }

    /// Whether the host offers a service we ask for (fs, keeper, ports...),
    /// as its hello declares it.
    pub fn offers(self: *const Client, service: []const u8) bool {
        const hello = std.json.parseFromSlice(std.json.Value, self.gpa, self.hello, .{}) catch return false;
        defer hello.deinit();
        const table = hello.value.object.get("services") orelse return false;
        if (table != .object) return false;
        const entry = table.object.get(service) orelse return false;
        if (entry != .object) return false;
        const ok = entry.object.get("ok") orelse return false;
        return switch (ok) {
            .bool => |b| b,
            else => false,
        };
    }

    pub fn errorText(self: *const Client) []const u8 {
        if (self.message_len != 0) return self.message_buf[0..self.message_len];
        if (self.last_error_len != 0) return self.last_error[0..self.last_error_len];
        return "the host refused";
    }

    fn remember(self: *Client, payload: []const u8) void {
        const len = @min(payload.len, self.last_error.len);
        @memcpy(self.last_error[0..len], payload[0..len]);
        self.last_error_len = len;
        self.message_len = 0;

        // {"error":{"code":"busy","message":"...", ...}}: the sentence, kept
        // as a copy, since the parse that finds it does not outlive the call.
        const parsed = std.json.parseFromSlice(std.json.Value, self.gpa, self.last_error[0..len], .{}) catch return;
        defer parsed.deinit();
        if (parsed.value != .object) return;
        const failure = parsed.value.object.get("error") orelse return;
        if (failure != .object) return;
        const message = failure.object.get("message") orelse return;
        if (message != .string) return;
        const copy = @min(message.string.len, self.message_buf.len);
        @memcpy(self.message_buf[0..copy], message.string[0..copy]);
        self.message_len = copy;
    }
};

/// The host's hello must speak our protocol and know the services we ask for.
pub fn checkHello(payload: []const u8) !void {
    const parsed = std.json.parseFromSlice(std.json.Value, std.heap.page_allocator, payload, .{}) catch
        return Error.BadHello;
    defer parsed.deinit();
    if (parsed.value != .object) return Error.BadHello;
    const which = parsed.value.object.get("proto") orelse return Error.BadHello;
    if (which != .integer or which.integer != @as(i64, proto)) return Error.ProtoMismatch;
}

/// The command a machine's home holds the host under, by protocol version.
pub fn command(buf: []u8, host_version: []const u8) ![]const u8 {
    return std.fmt.bufPrint(buf, "~/.herdr-mobile/bin/herdr-host-{s} serve", .{host_version});
}

test "a host's hello is checked for its protocol" {
    try checkHello("{\"proto\":1,\"host\":{\"version\":\"0.9.5\"},\"services\":{}}");
    try std.testing.expectError(Error.ProtoMismatch, checkHello("{\"proto\":2}"));
    try std.testing.expectError(Error.BadHello, checkHello("{\"host\":{}}"));
    try std.testing.expectError(Error.BadHello, checkHello("not json"));
}

test "the host's command names the version it was installed under" {
    var buf: [128]u8 = undefined;
    const text = try command(&buf, "0.9.5");
    try std.testing.expectEqualStrings("~/.herdr-mobile/bin/herdr-host-0.9.5 serve", text);
}
