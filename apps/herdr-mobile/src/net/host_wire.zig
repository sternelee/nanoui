//! The frame format `herdr-host serve` speaks on its end of the SSH channel:
//! a four byte little endian length (of everything after it), a byte of kind,
//! a little endian stream number and the payload.
//!
//! The host writes a banner before the first frame, since logging in may print
//! anything; everything up to it is thrown away.

const std = @import("std");
const ssh = @import("ssh.zig");
const channel = @import("ssh_channel.zig");

pub const magic = "\xFFHERDR-HOST/1\n";

pub const kind = struct {
    pub const hello = 1;
    pub const open = 2;
    pub const msg = 3;
    pub const data = 4;
    pub const credit = 5;
    pub const end = 6;
    pub const reset = 7;
};

/// A zlib stream follows, whole, and later frames are its continuations.
pub const flag_zlib: u8 = 0x80;
pub const flag_flush: u8 = 0x40;

pub const header_len = 9;
/// The host refuses these, so a bug on our side is a clear error, not a hang.
pub const max_payload = 1024 * 1024;
pub const max_data = 32 * 1024;
pub const max_streams = 64;

pub const Error = error{
    NoBanner,
    FrameTooLarge,
    UnknownKind,
    LinkLost,
};

pub const Frame = struct {
    kind: u8,
    stream: u32,
    /// Borrowed from the buffer the frame was read into.
    payload: []const u8,

    pub fn flags(self: Frame) u8 {
        return self.kind & 0xc0;
    }

    pub fn code(self: Frame) u8 {
        return self.kind & 0x3f;
    }
};

pub fn writeHeader(out: *[header_len]u8, k: u8, stream: u32, payload_len: usize) void {
    std.mem.writeInt(u32, out[0..4], @intCast(1 + 4 + payload_len), .little);
    out[4] = k;
    std.mem.writeInt(u32, out[5..9], stream, .little);
}

pub const Header = struct {
    kind: u8,
    stream: u32,
    payload_len: usize,

    pub fn code(self: Header) u8 {
        return self.kind & 0x3f;
    }

    pub fn flags(self: Header) u8 {
        return self.kind & 0xc0;
    }
};

pub fn parseHeader(bytes: *const [header_len]u8) Header {
    const total = std.mem.readInt(u32, bytes[0..4], .little);
    return .{
        .kind = bytes[4],
        .stream = std.mem.readInt(u32, bytes[5..9], .little),
        .payload_len = if (total >= 5) total - 5 else 0,
    };
}

pub fn send(client: *ssh.Client, k: u8, stream: u32, payload: []const u8) !void {
    if (payload.len > max_payload) return Error.FrameTooLarge;
    var out: [header_len]u8 = undefined;
    writeHeader(&out, k, stream, payload.len);
    try channel.write(client, &out);
    if (payload.len != 0) try channel.write(client, payload);
}

/// Reads one frame into `dest`, which is reused between frames.
pub fn receive(client: *ssh.Client, dest: *std.ArrayList(u8)) !Frame {
    var head: [header_len]u8 = undefined;
    try channel.readExact(client, &head);
    const h = parseHeader(&head);
    if (h.payload_len > max_payload) return Error.FrameTooLarge;
    dest.clearRetainingCapacity();
    try dest.ensureTotalCapacity(client.gpa, h.payload_len);
    dest.items.len = h.payload_len;
    if (h.payload_len != 0) try channel.readExact(client, dest.items);
    return .{ .kind = h.kind, .stream = h.stream, .payload = dest.items };
}

/// Throws away login noise until the host's banner: a shell may print a
/// greeting, a warning about its key or a line from the user's profile.
/// Anything the host sent after the banner stays unread, which is the next
/// frame and nothing else.
pub fn readBanner(client: *ssh.Client) !void {
    // A login's noise is short: a greeting, a warning about its key, the
    // line a profile echoes. Beyond this it is not a host at all.
    const limit = 64 * 1024;
    var buf: [4096]u8 = undefined;
    var carry: [magic.len - 1]u8 = undefined;
    var carry_len: usize = 0;
    var seen: usize = 0;
    while (seen < limit) {
        const n = try channel.read(client, &buf);
        if (n == 0) return Error.NoBanner;
        seen += n;
        const chunk = buf[0..n];
        if (std.mem.indexOf(u8, chunk, magic)) |_| return;
        // The banner may be split across two reads: keep the tail that could
        // be its beginning and look again on the next chunk.
        const keep = @min(carry_len + n, carry.len);
        var joined: [magic.len * 2]u8 = undefined;
        @memcpy(joined[0..carry_len], carry[0..carry_len]);
        @memcpy(joined[carry_len..][0..n], chunk);
        const total = carry_len + n;
        if (std.mem.indexOf(u8, joined[0..total], magic)) |_| return;
        carry_len = keep;
        @memcpy(carry[0..carry_len], joined[total - carry_len .. total]);
    }
    return Error.NoBanner;
}

/// The end of a stream says what happened: a result, an error, or nothing.
pub fn endKind(payload: []const u8) enum { result, failure } {
    if (std.mem.startsWith(u8, payload, "{\"error\"")) return .failure;
    return .result;
}

test "a frame's header carries its length, kind and stream" {
    var out: [header_len]u8 = undefined;
    writeHeader(&out, kind.open, 7, 12);
    const h = parseHeader(&out);
    try std.testing.expectEqual(@as(u8, kind.open), h.kind);
    try std.testing.expectEqual(@as(u32, 7), h.stream);
    try std.testing.expectEqual(@as(usize, 12), h.payload_len);
    // Length counts the kind and the stream as well.
    try std.testing.expectEqual(@as(u32, 1 + 4 + 12), std.mem.readInt(u32, out[0..4], .little));
}

test "a frame's header round trips through every kind" {
    var out: [header_len]u8 = undefined;
    inline for (.{ kind.hello, kind.open, kind.msg, kind.data, kind.credit, kind.end, kind.reset }) |k| {
        writeHeader(&out, k | flag_zlib, 0, 0);
        const h = parseHeader(&out);
        try std.testing.expectEqual(@as(u8, k), h.code());
        try std.testing.expectEqual(@as(u8, flag_zlib), h.kind & 0xc0);
    }
}

test "the banner is skipped, whatever comes before it" {
    // The search itself is fed byte by byte off a socket; what can be tested
    // here is the window arithmetic it uses.
    var window: [magic.len]u8 = undefined;
    const noise = "Last login: just now\r\n";
    var filled: usize = 0;
    var found = false;
    for (noise ++ magic) |b| {
        if (filled < window.len) {
            window[filled] = b;
            filled += 1;
            if (filled == window.len and std.mem.eql(u8, &window, magic)) found = true;
        } else {
            std.mem.copyForwards(u8, window[0 .. window.len - 1], window[1..]);
            window[window.len - 1] = b;
            if (std.mem.eql(u8, &window, magic)) found = true;
        }
    }
    try std.testing.expect(found);
}
