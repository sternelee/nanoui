//! SSH's transport: the packets, their padding, and the cipher that seals
//! them (RFC 4253 §6, RFC 5647 for AES-GCM), over a TCP stream from `std.Io`.
//!
//! Only what herdr needs is here: one algorithm per slot, chosen so the wire
//! stays simple. AES-256-GCM means no separate MAC and no block-cipher
//! padding rule; the packet's length field travels in the clear as the AEAD's
//! associated data, which is what OpenSSH does too.
const std = @import("std");
const Io = std.Io;

/// The message numbers this client reads or writes (RFC 4250 §4).
pub const msg = struct {
    pub const disconnect: u8 = 1;
    pub const ignore: u8 = 2;
    pub const unimplemented: u8 = 3;
    pub const debug: u8 = 4;
    pub const service_request: u8 = 5;
    pub const service_accept: u8 = 6;
    pub const ext_info: u8 = 7;
    pub const kexinit: u8 = 20;
    pub const newkeys: u8 = 21;
    pub const kex_init: u8 = 30;
    pub const kex_reply: u8 = 31;
    pub const userauth_request: u8 = 50;
    pub const userauth_failure: u8 = 51;
    pub const userauth_success: u8 = 52;
    pub const global_request: u8 = 80;
    pub const channel_open: u8 = 90;
    pub const channel_open_confirm: u8 = 91;
    pub const channel_open_failure: u8 = 92;
    pub const channel_window_adjust: u8 = 93;
    pub const channel_data: u8 = 94;
    pub const channel_extended_data: u8 = 95;
    pub const channel_eof: u8 = 96;
    pub const channel_close: u8 = 97;
    pub const channel_request: u8 = 98;
    pub const channel_success: u8 = 99;
    pub const channel_failure: u8 = 100;
};

/// The largest payload we accept. OpenSSH's own ceiling, so a peer cannot
/// make us allocate more than it.
pub const max_payload = 256 * 1024;

/// Set by the probe when a handshake needs watching.
pub var trace = false;

/// Probe-only: which GCM nonce layout to try.


/// Writes SSH's typed values into a growing byte list (RFC 4251 §5).
pub const Buf = struct {
    gpa: std.mem.Allocator,
    bytes: std.ArrayList(u8) = .empty,

    pub fn init(gpa: std.mem.Allocator) Buf {
        return .{ .gpa = gpa };
    }

    pub fn deinit(self: *Buf) void {
        self.bytes.deinit(self.gpa);
        self.* = undefined;
    }

    pub fn clear(self: *Buf) void {
        self.bytes.clearRetainingCapacity();
    }

    pub fn byte(self: *Buf, v: u8) !void {
        try self.bytes.append(self.gpa, v);
    }

    pub fn u32be(self: *Buf, v: u32) !void {
        var b: [4]u8 = undefined;
        std.mem.writeInt(u32, &b, v, .big);
        try self.bytes.appendSlice(self.gpa, &b);
    }

    pub fn boolean(self: *Buf, v: bool) !void {
        try self.byte(if (v) 1 else 0);
    }

    /// A string: its length, then its bytes.
    pub fn string(self: *Buf, s: []const u8) !void {
        try self.u32be(@intCast(s.len));
        try self.bytes.appendSlice(self.gpa, s);
    }

    /// A name-list: the names joined by commas, as a string.
    pub fn names(self: *Buf, list: []const []const u8) !void {
        var n: usize = 0;
        for (list) |s| n += s.len + 1;
        try self.u32be(@intCast(if (n == 0) 0 else n - 1));
        for (list, 0..) |s, i| {
            if (i != 0) try self.byte(',');
            try self.bytes.appendSlice(self.gpa, s);
        }
    }

    /// An mpint: a two's-complement big-endian number with no leading zero
    /// byte, and one added when the top bit is set so it stays positive.
    pub fn mpint(self: *Buf, mag: []const u8) !void {
        var at: usize = 0;
        while (at < mag.len and mag[at] == 0) at += 1;
        const body = mag[at..];
        const pad: usize = if (body.len > 0 and body[0] & 0x80 != 0) 1 else 0;
        try self.u32be(@intCast(body.len + pad));
        if (pad == 1) try self.byte(0);
        try self.bytes.appendSlice(self.gpa, body);
    }

    pub fn raw(self: *Buf, s: []const u8) !void {
        try self.bytes.appendSlice(self.gpa, s);
    }

    pub fn items(self: *const Buf) []const u8 {
        return self.bytes.items;
    }
};

/// Reads SSH's typed values out of a payload.
pub const Reader = struct {
    data: []const u8,
    at: usize = 0,

    pub const Error = error{Short};

    pub fn init(data: []const u8) Reader {
        return .{ .data = data };
    }

    pub fn byte(self: *Reader) Error!u8 {
        if (self.at + 1 > self.data.len) return error.Short;
        defer self.at += 1;
        return self.data[self.at];
    }

    pub fn u32be(self: *Reader) Error!u32 {
        if (self.at + 4 > self.data.len) return error.Short;
        defer self.at += 4;
        return std.mem.readInt(u32, self.data[self.at..][0..4], .big);
    }

    pub fn boolean(self: *Reader) Error!bool {
        return (try self.byte()) != 0;
    }

    pub fn string(self: *Reader) Error![]const u8 {
        const n = try self.u32be();
        if (self.at + n > self.data.len) return error.Short;
        defer self.at += @intCast(n);
        return self.data[self.at..][0..n];
    }

    pub fn rest(self: *Reader) []const u8 {
        const out = self.data[self.at..];
        self.at = self.data.len;
        return out;
    }

    pub fn done(self: *const Reader) bool {
        return self.at >= self.data.len;
    }
};

/// Whether `list` (a wire name-list) holds `name`.
pub fn nameListHas(list: []const u8, name: []const u8) bool {
    var it = std.mem.splitScalar(u8, list, ',');
    while (it.next()) |n| if (std.mem.eql(u8, n, name)) return true;
    return false;
}

/// One direction's keys after NEWKEYS.
pub const Keys = struct {
    /// How many packets this direction has sealed: GCM's counter.
    sealed: u32 = 0,
    key: [32]u8,
    iv: [12]u8,

    /// GCM's nonce is the key exchange's IV with its last eight bytes as a
    /// counter that advances once per sealed packet — which is what OpenSSH
    /// does through OpenSSL's `EVP_CTRL_GCM_IV_GEN`, and *not* the packet
    /// sequence number: the counter starts again at each key exchange.
    fn nonce(self: *const Keys, sealed: u32) [12]u8 {
        var n = self.iv;
        const base = std.mem.readInt(u64, n[4..12], .big);
        std.mem.writeInt(u64, n[4..12], base +% sealed, .big);
        return n;
    }
};

/// A TCP stream that speaks SSH's packets: plaintext until `seal` arms the
/// outgoing cipher and `open` the incoming one, AES-256-GCM after.
pub const Wire = struct {
    gpa: std.mem.Allocator,
    io: Io,
    stream: Io.net.Stream,
    reader: Io.net.Stream.Reader,
    writer: Io.net.Stream.Writer,
    read_buf: [16 * 1024]u8 = undefined,
    write_buf: [8 * 1024]u8 = undefined,
    out_keys: ?Keys = null,
    in_keys: ?Keys = null,
    seq_out: u32 = 0,
    seq_in: u32 = 0,

    pub fn init(gpa: std.mem.Allocator, io: Io, stream: Io.net.Stream) !*Wire {
        const self = try gpa.create(Wire);
        self.* = .{
            .gpa = gpa,
            .io = io,
            .stream = stream,
            .reader = undefined,
            .writer = undefined,
        };
        self.reader = stream.reader(io, &self.read_buf);
        self.writer = stream.writer(io, &self.write_buf);
        return self;
    }

    pub fn deinit(self: *Wire) void {
        self.stream.close(self.io);
        self.gpa.destroy(self);
    }

    fn take(self: *Wire, dest: []u8) !void {
        var at: usize = 0;
        while (at < dest.len) {
            const n = self.reader.interface.readSliceShort(dest[at..]) catch return error.LinkLost;
            if (n == 0) return error.LinkLost;
            at += n;
        }
    }

    pub fn send(self: *Wire, payload: []const u8) !void {
        if (payload.len == 0 or payload.len > max_payload) return error.Protocol;
        if (trace) std.debug.print("send type {d} payload {d} encrypted {}\n", .{ payload[0], payload.len, self.out_keys != null });
        var out: [4 + max_payload + 64]u8 = undefined;
        if (self.out_keys) |*keys| {
            // The associated data is the length field, which stays in the
            // clear; the body is padded to the cipher's 16-byte block.
            const body_len = paddedLength(payload.len, 16, 0);
            std.mem.writeInt(u32, out[0..4], @intCast(body_len), .big);
            out[4] = @intCast(body_len - 1 - payload.len);
            @memcpy(out[5..][0..payload.len], payload);
            @memset(out[5 + payload.len ..][0 .. body_len - 1 - payload.len], 0);
            var tag: [16]u8 = undefined;
            if (trace) {
                std.debug.print("send plain ", .{});
                for (out[0 .. 4 + body_len]) |b| std.debug.print("{x:0>2}", .{b});
                std.debug.print(" sealed {d} key ", .{keys.sealed});
                for (keys.key) |b| std.debug.print("{x:0>2}", .{b});
                std.debug.print(" iv ", .{});
                for (keys.nonce(keys.sealed)) |b| std.debug.print("{x:0>2}", .{b});
                std.debug.print("\n", .{});
            }
            const aad_len: usize = 4;
            const counter = keys.sealed;
            std.crypto.aead.aes_gcm.Aes256Gcm.encrypt(
                out[4..][0..body_len],
                &tag,
                out[4..][0..body_len],
                out[0..aad_len],
                keys.nonce(counter),
                keys.key,
            );
            @memcpy(out[4 + body_len ..][0..16], &tag);
            try self.flush(out[0 .. 4 + body_len + 16]);
        } else {
            const body_len = paddedLength(payload.len, 8, 4);
            std.mem.writeInt(u32, out[0..4], @intCast(body_len), .big);
            out[4] = @intCast(body_len - 1 - payload.len);
            @memcpy(out[5..][0..payload.len], payload);
            @memset(out[5 + payload.len ..][0 .. body_len - 1 - payload.len], 0);
            try self.flush(out[0 .. 4 + body_len]);
        }
        self.seq_out +%= 1;
        if (self.out_keys) |*keys| keys.sealed +%= 1;
    }

    fn flush(self: *Wire, bytes: []const u8) !void {
        if (trace) {
            std.debug.print("wire out {d} ", .{bytes.len});
            for (bytes) |b| std.debug.print("{x:0>2}", .{b});
            std.debug.print("\n", .{});
        }
        self.writer.interface.writeAll(bytes) catch return error.LinkLost;
        self.writer.interface.flush() catch return error.LinkLost;
    }

    /// Reads one packet's payload. The result points into `dest`.
    pub fn receive(self: *Wire, dest: []u8) ![]u8 {
        var len_bytes: [4]u8 = undefined;
        try self.take(&len_bytes);
        const body_len = std.mem.readInt(u32, &len_bytes, .big);
        if (trace) std.debug.print("recv body {d} encrypted {}\n", .{ body_len, self.in_keys != null });
        if (body_len < 12 or body_len > max_payload or body_len > dest.len) return error.Protocol;
        const body = dest[0..body_len];
        if (self.in_keys) |*keys| {
            var tag: [16]u8 = undefined;
            try self.take(body);
            try self.take(&tag);
            std.crypto.aead.aes_gcm.Aes256Gcm.decrypt(
                body,
                body,
                tag,
                len_bytes[0..4],
                keys.nonce(keys.sealed),
                keys.key,
            ) catch return error.Sealed;
        } else {
            try self.take(body);
        }
        self.seq_in +%= 1;
        if (self.in_keys) |*keys| keys.sealed +%= 1;
        const pad = body[0];
        if (@as(usize, pad) + 1 > body_len) return error.Protocol;
        return body[1 .. body_len - pad];
    }

    /// Reads packets, dropping the ones nothing acts on, until a real one:
    /// returns its type, with the payload in `dest`.
    pub fn next(self: *Wire, dest: []u8) !struct { kind: u8, payload: []const u8 } {
        while (true) {
            const p = try self.receive(dest);
            if (p.len == 0) return error.Protocol;
            switch (p[0]) {
                msg.ignore, msg.debug, msg.unimplemented, msg.ext_info => continue,
                msg.disconnect => return error.DisconnectedByPeer,
                else => return .{ .kind = p[0], .payload = p },
            }
        }
    }

    /// The version string line, and nothing after it: a server may send
    /// other lines first, which are dropped (RFC 4253 §4.2).
    pub fn readVersion(self: *Wire, dest: []u8) ![]const u8 {
        var line: std.ArrayList(u8) = .empty;
        defer line.deinit(self.gpa);
        var got: usize = 0;
        while (got < 255 * 50) : (got += 1) {
            const b = try self.readByte();
            if (b == '\n') {
                if (line.items.len > 0 and line.items[line.items.len - 1] == '\r') _ = line.pop();
                const text = line.items;
                if (std.mem.startsWith(u8, text, "SSH-")) {
                    if (text.len > dest.len) return error.Protocol;
                    @memcpy(dest[0..text.len], text);
                    return dest[0..text.len];
                }
                line.clearRetainingCapacity();
                continue;
            }
            if (line.items.len > 8000) return error.Protocol;
            try line.append(self.gpa, b);
        }
        return error.Protocol;
    }

    fn readByte(self: *Wire) !u8 {
        var one: [1]u8 = undefined;
        try self.take(&one);
        return one[0];
    }
};

/// The body length a packet of `payload_len` needs: padding length, payload
/// and padding, a whole number of `block`s and at least four padding bytes.
/// How long the body (padding length byte, payload, padding) has to be.
/// `aligned` is what must end up a multiple of the block: the length field
/// and the body in the clear, only the body under GCM — where the length
/// travels as associated data and is not counted (RFC 5647 §7.3).
fn dump(what: []const u8, bytes: []const u8) void {
    std.debug.print("DBG {s} ", .{what});
    for (bytes) |b| std.debug.print("{x:0>2}", .{b});
    std.debug.print("\n", .{});
}

fn paddedLength(payload_len: usize, block: usize, aligned: usize) usize {
    const without = 1 + payload_len; // padding length byte + payload
    var pad = block - (aligned + without) % block;
    if (pad < 4) pad += block;
    return without + pad;
}

test "an mpint keeps its sign" {
    const gpa = std.testing.allocator;
    var b = Buf.init(gpa);
    defer b.deinit();
    try b.mpint(&.{ 0x00, 0x00, 0x80 });
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 2, 0, 0x80 }, b.items());

    b.clear();
    try b.mpint(&.{ 0x01, 0x02 });
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 2, 1, 2 }, b.items());

    b.clear();
    try b.mpint(&.{});
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0 }, b.items());
}

test "strings and name-lists read back" {
    const gpa = std.testing.allocator;
    var b = Buf.init(gpa);
    defer b.deinit();
    try b.names(&.{ "a", "bc", "d" });
    try b.string("hello");
    try b.u32be(7);

    const items = b.items();
    var r = Reader.init(items);
    const list = try r.string();
    try std.testing.expect(nameListHas(list, "bc"));
    try std.testing.expectEqualStrings("hello", try r.string());
    try std.testing.expectEqual(@as(u32, 7), try r.u32be());
    try std.testing.expect(r.done());
}

test "packets pad to the cipher's block" {
    // Four length bytes plus the body is a whole number of blocks, and the
    // padding is between 4 and 4 + block - 1 bytes (RFC 4253 §6).
    for (0..80) |n| {
        inline for (.{ 8, 16 }) |block| {
            const clear = paddedLength(n, block, 4);
            try std.testing.expectEqual(@as(usize, 0), (4 + clear) % block);
            // Under GCM only the body is a multiple of the block.
            const sealed = paddedLength(n, block, 0);
            try std.testing.expectEqual(@as(usize, 0), sealed % block);
            inline for (.{ clear, sealed }) |len| {
                const pad = len - 1 - n;
                try std.testing.expect(pad >= 4);
                try std.testing.expect(pad < 4 + block);
            }
        }
    }
}
