//! The one channel's traffic: what the remote command prints, what it is
//! sent, and the window credit that keeps either side from stalling.
//!
//! These are free functions on `ssh.Client` rather than methods so the
//! client file stays the handshake and this file stays the stream.
const std = @import("std");
const w = @import("ssh_wire.zig");
const ssh = @import("ssh.zig");

const Buf = w.Buf;
const Reader = w.Reader;
const Client = ssh.Client;

/// Reads until the remote command has data: fills `dest` and returns how
/// much, 0 when it has closed the channel. The server is credited back as it
/// is consumed, so a chatty agent never stalls on us.
/// Fills `dest` from the channel, or fails: a frame is not something to
/// half-read.
pub fn readExact(client: *Client, dest: []u8) !void {
    var at: usize = 0;
    while (at < dest.len) {
        const n = try read(client, dest[at..]);
        if (n == 0) return error.LinkLost;
        at += n;
    }
}

pub fn read(client: *Client, dest: []u8) !usize {
    // Whatever the last frame left over comes first.
    if (drain(client, dest)) |n| return n;
    while (true) {
        if (client.channel.closed) return 0;
        const p = try client.wire.next(client.scratch);
        var r = Reader.init(p.payload[1..]);
        switch (p.kind) {
            w.msg.channel_data => {
                _ = try r.u32be(); // recipient: the one channel there is
                const data = try r.string();
                try credit(client, data.len);
                try client.channel.pending.appendSlice(client.gpa, data);
                channel_drain: {
                    if (drain(client, dest)) |n| return n;
                    break :channel_drain;
                }
            },
            w.msg.channel_extended_data => {
                _ = try r.u32be();
                _ = try r.u32be(); // data type: 1 is stderr
                const data = try r.string();
                if (client.channel.stderr_len >= client.channel.stderr_buf.len) {
                    try credit(client, data.len);
                    continue;
                }
                const room = client.channel.stderr_buf.len - client.channel.stderr_len;
                const n = @min(data.len, room);
                @memcpy(client.channel.stderr_buf[client.channel.stderr_len..][0..n], data[0..n]);
                client.channel.stderr_len += n;
                try credit(client, data.len);
            },
            w.msg.channel_eof => client.channel.eof = true,
            w.msg.channel_close => {
                // The status arrives before the close, so the close is the end.
                client.channel.eof = true;
                client.channel.closed = true;
                try replyClose(client);
            },
            w.msg.channel_request => {
                try requestReply(client, p.payload[1..]);
            },
            w.msg.channel_window_adjust => {
                _ = try r.u32be();
                client.channel.remote_window +|= try r.u32be();
            },
            w.msg.channel_success, w.msg.channel_failure => {},
            w.msg.global_request => try refuse(client, p.payload[1..]),
            // No rekey: a connection that outlives its keys is replaced by a
            // new one, which costs one handshake and keeps the code simple.
            w.msg.kexinit => return error.Protocol,
            else => return error.Protocol,
        }
        if (client.channel.closed) return 0;
    }
}

/// Sends bytes to the remote command, in the sizes and credit it allows.
pub fn write(client: *Client, data: []const u8) !void {
    var at: usize = 0;
    while (at < data.len) {
        while (client.channel.remote_window == 0) {
            // The far side has to give credit back before we can say more;
            // its packets arrive on the same connection, so read them.
            const n = try read(client, client.scratch);
            if (n == 0) return error.LinkLost;
        }
        const room: usize = @min(client.channel.remote_max_packet, client.channel.remote_window);
        const n = @min(room, data.len - at);
        var b = Buf.init(client.gpa);
        defer b.deinit();
        try b.byte(w.msg.channel_data);
        try b.u32be(client.channel.remote_id);
        try b.string(data[at..][0..n]);
        try client.wire.send(b.items());
        client.channel.remote_window -= @intCast(n);
        at += n;
    }
}

/// Says nothing more will be sent, and waits for the far side to agree.
pub fn close(client: *Client) !void {
    var b = Buf.init(client.gpa);
    defer b.deinit();
    try b.byte(w.msg.channel_eof);
    try b.u32be(client.channel.remote_id);
    try client.wire.send(b.items());
    try replyClose(client);
}

/// Gives the server back the window credit its bytes used.
fn credit(client: *Client, used: usize) !void {
    var b = Buf.init(client.gpa);
    defer b.deinit();
    try b.byte(w.msg.channel_window_adjust);
    try b.u32be(client.channel.remote_id);
    try b.u32be(@intCast(used));
    try client.wire.send(b.items());
}

fn replyClose(client: *Client) !void {
    var b = Buf.init(client.gpa);
    defer b.deinit();
    try b.byte(w.msg.channel_close);
    try b.u32be(client.channel.remote_id);
    try client.wire.send(b.items());
}

/// A channel request from the server is almost always `exit-status`; the
/// status is kept and the request refused, since nothing else is offered.
fn requestReply(client: *Client, payload: []const u8) !void {
    var r = Reader.init(payload);
    _ = try r.u32be(); // recipient channel
    const name = try r.string();
    const want_reply = try r.boolean();
    // The only request OpenSSH sends on an exec channel is the status.
    if (std.mem.eql(u8, name, "exit-status")) client.channel.exit_status = try r.u32be();
    if (want_reply) try failure(client);
}

fn failure(client: *Client) !void {
    var b = Buf.init(client.gpa);
    defer b.deinit();
    try b.byte(w.msg.channel_failure);
    try b.u32be(client.channel.remote_id);
    try client.wire.send(b.items());
}

fn refuse(client: *Client, payload: []const u8) !void {
    var r = Reader.init(payload);
    _ = try r.u32be(); // recipient channel
    _ = try r.string(); // request name
    if (try r.boolean()) try failure(client);
}

/// Hands over what is buffered, or null when nothing is.
fn drain(client: *Client, dest: []u8) ?usize {
    const pending = client.channel.pending;
    const left = pending.items.len - client.channel.pending_at;
    if (left == 0) {
        client.channel.pending.clearRetainingCapacity();
        client.channel.pending_at = 0;
        return null;
    }
    const n = @min(dest.len, left);
    @memcpy(dest[0..n], pending.items[client.channel.pending_at..][0..n]);
    client.channel.pending_at += n;
    if (client.channel.pending_at == pending.items.len) {
        client.channel.pending.clearRetainingCapacity();
        client.channel.pending_at = 0;
    }
    return n;
}
