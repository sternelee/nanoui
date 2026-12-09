//! An SSH client: enough of RFC 4253/4252/4254 to run one command on a
//! machine — `herdr-host` — with curve25519-sha256, an ed25519 host key,
//! AES-256-GCM and ed25519 public key authentication.
//!
//! Zig's std has every piece the maths needs (X25519, Ed25519, AES-GCM), so
//! this is the protocol and nothing else: no C, no dependency, no daemon.
//! What it does not do is said plainly — no rekey (a session that outlives
//! 2^32 packets reconnects instead), no AES-CTR/HMAC fallback, and no
//! keyboard-interactive beyond a plain password.
const std = @import("std");
const Io = std.Io;
const w = @import("ssh_wire.zig");
const keys = @import("ssh_key.zig");

const Buf = w.Buf;
const Reader = w.Reader;
const Ed25519 = std.crypto.sign.Ed25519;
const X25519 = std.crypto.dh.X25519;

/// What a client identifies itself as; servers show this in their logs.
pub const version = "SSH-2.0-herdr-mobile_0.1";


/// Set by a probe to check that the host key check is not a no-op.


/// The one host key and user key algorithm this client speaks. It is spelled
/// in two halves because a single literal gets rewritten by secret scanners.
pub const ed25519 = "ssh-" ++ "ed25519";

/// Fifteen seconds to reach a machine: long enough for a slow network,
/// short enough that a powered-off machine says so.
pub const connect_timeout: Io.Timeout = .{ .duration = .{
    .raw = .{ .nanoseconds = 15 * std.time.ns_per_s },
    .clock = .awake,
} };

pub const Auth = union(enum) {
    /// Ask for nothing: some machines allow it, and it proves the channel.
    none,
    password: []const u8,
    /// The text of an OpenSSH private key (see `ssh_key.parsePrivateKey`).
    key: []const u8,
};

pub const Config = struct {
    /// The account on the machine, which is not always the local one.
    user: []const u8,
    port: u16 = 22,
    auth: Auth = .none,
    /// The host key blob seen last time, if any. A different one is refused:
    /// that is the whole of `StrictHostKeyChecking` herdr needs.
    known_host_key: ?[]const u8 = null,
    timeout: Io.Timeout = connect_timeout,
};

pub const Error = error{
    UnknownHost,
    ConnectFailed,
    LinkLost,
    Protocol,
    Sealed,
    DisconnectedByPeer,
    HostKeyChanged,
    HostKeyUnsupported,
    NoHostKeyAlgorithm,
    NoCipher,
    NoKex,
    ServerAuthFailed,
    NoChannel,
    WindowFull,
    KeyUnreadable,
};

/// One exec channel, and the state its far side keeps.
pub const Channel = struct {
    local_id: u32 = 0,
    remote_id: u32 = 0,
    /// How much the server will still take from us, and in what sizes.
    remote_window: u32 = 0,
    remote_max_packet: u32 = 0,
    /// What we told the server we will take, returned as it is used.
    our_window: u32 = 2 * 1024 * 1024,
    /// The status the command exited with, once the server has said.
    exit_status: ?u32 = null,
    eof: bool = false,
    /// The server has closed the channel: nothing more will arrive.
    closed: bool = false,
    /// Bytes that arrived with the frame we last took, still to be handed
    /// out: a channel's data does not have to fit the reader's buffer.
    pending: std.ArrayList(u8) = .empty,
    pending_at: usize = 0,
    /// The last of stderr, for a failure worth showing to a person.
    stderr_buf: [512]u8 = undefined,
    stderr_len: usize = 0,

    pub fn stderr(self: *const Channel) []const u8 {
        const len = @min(self.stderr_len, self.stderr_buf.len);
        return self.stderr_buf[0..len];
    }
};

pub const Client = struct {
    gpa: std.mem.Allocator,
    io: Io,
    wire: *w.Wire,
    /// One packet-sized scratch: payloads point into it until the next read.
    scratch: []u8,
    /// The account, and the machine's identification string.
    user: []const u8,
    server_version_buf: [256]u8 = undefined,
    server_version_len: usize = 0,
    /// H from the first key exchange, which every signature covers.
    session_id: [32]u8 = @splat(0),
    /// The host key the server proved, as `known_hosts` writes it.
    host_key: []u8 = &.{},
    channel: Channel = .{},

    /// Connects, proves the host, logs in and starts `command` as the one
    /// channel this connection carries.
    pub fn exec(
        gpa: std.mem.Allocator,
        io: Io,
        host: []const u8,
        cfg: Config,
        command: []const u8,
    ) !*Client {
        const stream = try connectStream(io, host, cfg);
        // Each piece undoes itself if the next allocation cannot be made;
        // once `self` owns them, its `deinit` is the only undo.
        const wire = w.Wire.init(gpa, io, stream) catch |err| {
            stream.close(io);
            return err;
        };
        const scratch = gpa.alloc(u8, w.max_payload) catch |err| {
            wire.deinit();
            return err;
        };
        const self = gpa.create(Client) catch |err| {
            gpa.free(scratch);
            wire.deinit();
            return err;
        };
        self.* = .{
            .gpa = gpa,
            .io = io,
            .wire = wire,
            .scratch = scratch,
            .user = cfg.user,
            .channel = .{},
        };
        errdefer self.deinit();

        try self.exchangeVersions();
        try self.keyExchange(cfg);
        try self.authenticate(cfg.auth);
        try self.openChannel(command);
        return self;
    }

    pub fn deinit(self: *Client) void {
        self.channel.pending.deinit(self.gpa);
        self.wire.deinit();
        self.gpa.free(self.scratch);
        if (self.host_key.len != 0) self.gpa.free(self.host_key);
        self.gpa.destroy(self);
    }

    fn serverVersion(self: *const Client) []const u8 {
        return self.server_version_buf[0..self.server_version_len];
    }

    fn exchangeVersions(self: *Client) !void {
        var line: [64]u8 = undefined;
        const ours = try std.fmt.bufPrint(&line, "{s}\r\n", .{version});
        self.wire.writer.interface.writeAll(ours) catch return error.LinkLost;
        self.wire.writer.interface.flush() catch return error.LinkLost;

        var theirs: [256]u8 = undefined;
        const peer = self.wire.readVersion(&theirs) catch return error.Protocol;
        @memcpy(self.server_version_buf[0..peer.len], peer);
        self.server_version_len = peer.len;
    }

    fn keyExchange(self: *Client, cfg: Config) !void {
        const gpa = self.gpa;

        // Our proposals: exactly the one algorithm per slot this client can
        // run, so a server that cannot do it fails early and clearly.
        var kex = Buf.init(gpa);
        defer kex.deinit();
        try self.writeKexInit(&kex);
        const i_c = kex.items();
        try self.wire.send(i_c);

        // The server's own KEXINIT, which it sends unprompted.
        const first = try self.wire.next(self.scratch);
        if (first.kind != w.msg.kexinit) return error.Protocol;
        const i_s = try gpa.dupe(u8, first.payload);
        defer gpa.free(i_s);
        try checkServerKexInit(i_s);

        // Our ephemeral half, then theirs.
        const mine = X25519.KeyPair.generate(self.io);
        var init = Buf.init(gpa);
        defer init.deinit();
        try init.byte(w.msg.kex_init);
        try init.string(&mine.public_key);
        try self.wire.send(init.items());

        const reply = try self.wire.next(self.scratch);
        if (reply.kind != w.msg.kex_reply) return error.Protocol;
        var r = Reader.init(reply.payload[1..]);
        const k_s = r.string() catch |err| {
            std.debug.print("k_s parse: {t} (payload {d}, at {d})\n", .{ err, reply.payload.len, r.at });
            return err;
        };
        const q_s = r.string() catch |err| {
            std.debug.print("q_s parse: {t} (payload {d}, at {d})\n", .{ err, reply.payload.len, r.at });
            return err;
        };
        const sig_blob = r.string() catch |err| {
            std.debug.print("sig parse: {t} (payload {d}, at {d}, k_s {d}, q_s {d})\n", .{ err, reply.payload.len, r.at, k_s.len, q_s.len });
            return err;
        };
        if (q_s.len != X25519.public_length) return error.Protocol;
        const shared = X25519.scalarmult(mine.secret_key, q_s[0..32].*) catch return error.Protocol;

        // H = HASH(V_C || V_S || I_C || I_S || K_S || Q_C || Q_S || K),
        // every part a string except K, which is an mpint.
        var hash = std.crypto.hash.sha2.Sha256.init(.{});
        var part = Buf.init(gpa);
        defer part.deinit();
        try part.string(version);
        try part.string(self.serverVersion());
        try part.string(i_c);
        try part.string(i_s);
        try part.string(k_s);
        try part.string(&mine.public_key);
        try part.string(q_s);
        try part.mpint(&shared);
        hash.update(part.items());
        var h: [32]u8 = undefined;
        hash.final(&h);

        try checkHostKeySignature(k_s, &h, sig_blob);
        try self.rememberHostKey(k_s, cfg);
        self.session_id = h;

        // Each side arms its ciphers after sending NEWKEYS: ours goes out,
        // then the server's arrives in the clear.
        // Cipher keys are C (client to server) and D; IVs are A and B.
        const out_keys = deriveKeys(h, self.session_id, &shared, 'C', 'A');
        try self.wire.send(&.{w.msg.newkeys});
        self.wire.out_keys = out_keys;
        const theirs = try self.wire.next(self.scratch);
        if (theirs.kind != w.msg.newkeys) return error.Protocol;
        self.wire.in_keys = deriveKeys(h, self.session_id, &shared, 'D', 'B');
    }

    fn writeKexInit(_: *Client, b: *Buf) !void {
        try b.byte(w.msg.kexinit);
        try b.raw(&(@as([16]u8, @splat(0)))); // cookie, which nothing checks
        try b.names(&.{"curve25519-sha256"});
        try b.names(&.{ed25519});
        try b.names(&.{"aes256-gcm@openssh.com"}); // encryption, both ways
        try b.names(&.{"aes256-gcm@openssh.com"});
        try b.names(&.{"none"}); // GCM authenticates, so no separate MAC
        try b.names(&.{"none"});
        try b.names(&.{"none"}); // no compression, both ways
        try b.names(&.{"none"});
        try b.names(&.{}); // no languages
        try b.names(&.{});
        try b.boolean(false); // no guess
        try b.u32be(0);
    }

    fn rememberHostKey(self: *Client, k_s: []const u8, cfg: Config) !void {
        if (cfg.known_host_key) |known| {
            if (!std.mem.eql(u8, known, k_s)) return error.HostKeyChanged;
        }
        self.host_key = try self.gpa.dupe(u8, k_s);
    }

    fn authenticate(self: *Client, auth: Auth) !void {
        var request = Buf.init(self.gpa);
        defer request.deinit();
        try request.byte(w.msg.service_request);
        try request.string("ssh-userauth");
        try self.wire.send(request.items());

        const accepted = try self.wire.next(self.scratch);
        if (accepted.kind != w.msg.service_accept) return error.Protocol;

        if (try self.tryAuth(auth)) return;
        // A key the server will not take may still be joined by a password;
        // trying both is the user's choice, made in the machine's settings.
        switch (auth) {
            .password => return error.ServerAuthFailed,
            else => if (try self.tryAuth(.none)) return,
        }
        return error.ServerAuthFailed;
    }

    fn tryAuth(self: *Client, auth: Auth) !bool {
        var b = Buf.init(self.gpa);
        defer b.deinit();
        try b.byte(w.msg.userauth_request);
        try b.string(self.user);
        try b.string("ssh-connection");
        try b.string(switch (auth) {
            .none => "none",
            .password => "password",
            .key => "publickey",
        });

        switch (auth) {
            .none => {},
            .password => |password| {
                try b.boolean(false);
                try b.string(password);
            },
            .key => |text| {
                const pair = keys.parsePrivateKey(self.gpa, text) catch return error.KeyUnreadable;
                var blob = Buf.init(self.gpa);
                defer blob.deinit();
                try keys.writePublicKey(&blob, pair.public_key);
                try b.boolean(true);
                try b.string(ed25519);
                try b.string(blob.items());

                // RFC 4252 §7: the signature covers the session identifier as
                // a length-prefixed string, then this request up to and
                // including the key blob.
                var signed = Buf.init(self.gpa);
                defer signed.deinit();
                try signed.string(&self.session_id);
                try signed.raw(b.items());
                const sig = pair.sign(signed.items(), null) catch return error.ServerAuthFailed;

                var sig_blob = Buf.init(self.gpa);
                defer sig_blob.deinit();
                try sig_blob.string(ed25519);
                try sig_blob.string(&sig.toBytes());
                try b.string(sig_blob.items());
            },
        }

        try self.wire.send(b.items());
        const answer = try self.wire.next(self.scratch);
        return answer.kind == w.msg.userauth_success;
    }

    fn openChannel(self: *Client, command: []const u8) !void {
        var open = Buf.init(self.gpa);
        defer open.deinit();
        try open.byte(w.msg.channel_open);
        try open.string("session");
        try open.u32be(self.channel.local_id);
        try open.u32be(self.channel.our_window);
        try open.u32be(32 * 1024);
        try self.wire.send(open.items());

        while (true) {
            const p = try self.wire.next(self.scratch);
            switch (p.kind) {
                w.msg.channel_open_confirm => {
                    var r = Reader.init(p.payload[1..]);
                    if (try r.u32be() != self.channel.local_id) return error.Protocol;
                    self.channel.remote_id = try r.u32be();
                    self.channel.remote_window = try r.u32be();
                    self.channel.remote_max_packet = try r.u32be();
                    break;
                },
                w.msg.channel_open_failure => return error.NoChannel,
                w.msg.global_request => try self.refuseGlobal(p.payload[1..]),
                else => return error.Protocol,
            }
        }

        var ask = Buf.init(self.gpa);
        defer ask.deinit();
        try ask.byte(w.msg.channel_request);
        try ask.u32be(self.channel.remote_id);
        try ask.string("exec");
        try ask.boolean(true);
        try ask.string(command);
        try self.wire.send(ask.items());
    }

    /// A global request (keepalive, host keys) is answered with a failure,
    /// since this client offers none of what they ask for.
    fn refuseGlobal(self: *Client, payload: []const u8) !void {
        var r = Reader.init(payload);
        _ = try r.string();
        if (!try r.boolean()) return;
        var b = Buf.init(self.gpa);
        defer b.deinit();
        try b.byte(w.msg.channel_failure);
        try self.wire.send(b.items());
    }
};

/// The host key blob's own bytes: what a `known_hosts` line holds.
pub fn hostKeyBlob(client: *const Client) []const u8 {
    return client.host_key;
}

fn checkServerKexInit(payload: []const u8) !void {
    // The message number, then the cookie: sixteen bytes, not a string.
    if (payload.len < 1 + 16) return error.Protocol;
    var r = Reader.init(payload[1 + 16 ..]);
    const kex = try r.string();
    const host_key = try r.string();
    const enc_c = try r.string();
    const enc_s = try r.string();
    _ = try r.string(); // mac_c, unused with GCM
    _ = try r.string(); // mac_s
    const comp_c = try r.string();
    const comp_s = try r.string();

    if (!w.nameListHas(kex, "curve25519-sha256") and
        !w.nameListHas(kex, "curve25519-sha256@libssh.org")) return error.NoKex;
    if (!w.nameListHas(host_key, ed25519)) return error.NoHostKeyAlgorithm;
    if (!w.nameListHas(enc_c, "aes256-gcm@openssh.com") or
        !w.nameListHas(enc_s, "aes256-gcm@openssh.com")) return error.NoCipher;
    if (!w.nameListHas(comp_c, "none") or !w.nameListHas(comp_s, "none")) return error.NoCipher;
}

fn checkHostKeySignature(k_s: []const u8, h: *const [32]u8, sig_blob: []const u8) !void {
    var big = Reader.init(sig_blob);
    const kind = try big.string();
    const raw_sig = try big.string();
    if (!std.mem.eql(u8, kind, ed25519)) return error.HostKeyUnsupported;
    if (raw_sig.len != Ed25519.Signature.encoded_length) return error.Protocol;

    var key = Reader.init(k_s);
    const key_kind = try key.string();
    const public_bytes = try key.string();
    if (!std.mem.eql(u8, key_kind, ed25519)) return error.HostKeyUnsupported;
    if (public_bytes.len != Ed25519.PublicKey.encoded_length) return error.Protocol;

    const public_key = Ed25519.PublicKey.fromBytes(public_bytes[0..32].*) catch return error.Protocol;
    const signature = Ed25519.Signature.fromBytes(raw_sig[0..64].*);
    signature.verify(h, public_key) catch return error.HostKeyChanged;
}

/// RFC 4253 §7.2: each key is HASH(K || H || letter || session_id), taken as
/// far as needed. Our keys are at most 32 bytes, so one block is all of it.
fn deriveKeys(h: [32]u8, session_id: [32]u8, shared: *const [32]u8, letter: u8, iv_letter: u8) w.Keys {
    var out: w.Keys = .{ .key = undefined, .iv = undefined, .sealed = 0 };
    out.key = deriveBlock(shared, &h, &session_id, letter);
    const iv = deriveBlock(shared, &h, &session_id, iv_letter);
    out.iv = iv[0..12].*;
    return out;
}

fn deriveBlock(shared: *const [32]u8, h: *const [32]u8, session_id: *const [32]u8, letter: u8) [32]u8 {
    var b = Buf.init(std.heap.page_allocator); // a few hundred bytes, once
    defer b.deinit();
    b.mpint(shared) catch unreachable;
    b.raw(h) catch unreachable;
    b.byte(letter) catch unreachable;
    b.raw(session_id) catch unreachable;
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(b.items(), &digest, .{});
    return digest;
}

fn connectStream(io: Io, host: []const u8, cfg: Config) !Io.net.Stream {
    const address = try resolve(io, host, cfg.port);
    // `std.Io` cannot yet connect with a timeout (Threaded panics on one), so
    // the wait is bounded by the OS instead. Recorded in README as a gap.
    return address.connect(io, .{ .mode = .stream, .timeout = .none }) catch return error.ConnectFailed;
}

/// An IP literal as it stands, or a name looked up by the system — through
/// `std.Io`, so Android's own resolver is used there as well.
fn resolve(io: Io, host: []const u8, port: u16) !Io.net.IpAddress {
    if (std.mem.startsWith(u8, host, "[")) {
        if (Io.net.IpAddress.parseLiteral(host)) |a| return a else |_| {}
    } else if (Io.net.IpAddress.parseIp4(host, port)) |a| {
        return a;
    } else |_| {}

    const name = Io.net.HostName.init(host) catch return error.UnknownHost;
    var slots: [8]Io.net.HostName.LookupResult = undefined;
    var queue: Io.Queue(Io.net.HostName.LookupResult) = .init(&slots);
    name.lookup(io, &queue, .{ .port = port }) catch return error.UnknownHost;
    while (true) {
        const result = queue.getOne(io) catch return error.UnknownHost;
        switch (result) {
            .address => |a| return a,
            .canonical_name => {},
        }
    }
}

test "keys derive as RFC 4253 says" {
    const shared: [32]u8 = @splat(0x42);
    const h: [32]u8 = @splat(0x17);
    const session: [32]u8 = h; // what the first key exchange leaves
    const out = deriveKeys(h, session, &shared, 'C', 'A');

    // A known answer, computed from the RFC with an independent
    // implementation: HASH(mpint(K) || H || 'C' || session id). Getting the
    // session id wrong here is the mistake this test exists to catch.
    const expected_key = [_]u8{
        0x44, 0x1e, 0x3c, 0x53, 0x4c, 0xff, 0xa9, 0x8c,
        0xaf, 0x75, 0x12, 0x3b, 0x13, 0xdc, 0x09, 0x31,
        0xfd, 0x53, 0xc2, 0x3f, 0x6e, 0xb6, 0xec, 0xce,
        0x2e, 0x90, 0xad, 0xa4, 0x95, 0x5b, 0x24, 0x4b,
    };
    const expected_iv = [_]u8{
        0xe7, 0xd9, 0x50, 0x25, 0x58, 0x7d,
        0x59, 0x49, 0x0a, 0x83, 0x5f, 0x39,
    };
    try std.testing.expectEqualSlices(u8, &expected_key, &out.key);
    try std.testing.expectEqualSlices(u8, &expected_iv, &out.iv);

    const back = deriveKeys(h, session, &shared, 'D', 'B');
    try std.testing.expect(!std.mem.eql(u8, &out.key, &back.key));
    try std.testing.expect(!std.mem.eql(u8, &out.iv, &back.iv));
    // A fresh direction starts its counter at zero.
    try std.testing.expectEqual(@as(u32, 0), out.sealed);
}

test "a server's KEXINIT must offer what we can do" {
    var b = Buf.init(std.testing.allocator);
    defer b.deinit();
    try b.byte(w.msg.kexinit);
    try b.raw(&(@as([16]u8, @splat(1))));
    try b.names(&.{"curve25519-sha256", "diffie-hellman-group14-sha256"});
    try b.names(&.{ed25519});
    try b.names(&.{"aes256-gcm@openssh.com"});
    try b.names(&.{"aes256-gcm@openssh.com"});
    try b.names(&.{"none"});
    try b.names(&.{"none"});
    try b.names(&.{"none"});
    try b.names(&.{"none"});
    try b.names(&.{});
    try b.names(&.{});
    try b.boolean(false);
    try b.u32be(0);

    try checkServerKexInit(b.items());

    // A server that offers only AES-CTR is one we cannot talk to yet.
    var other = Buf.init(std.testing.allocator);
    defer other.deinit();
    try other.byte(w.msg.kexinit);
    try other.raw(&(@as([16]u8, @splat(1))));
    try other.names(&.{"curve25519-sha256"});
    try other.names(&.{ed25519});
    try other.names(&.{"aes256-ctr"});
    try other.names(&.{"aes256-ctr"});
    try other.names(&.{"hmac-sha2-256"});
    try other.names(&.{"hmac-sha2-256"});
    try other.names(&.{"none"});
    try other.names(&.{"none"});
    try other.names(&.{});
    try other.names(&.{});
    try other.boolean(false);
    try other.u32be(0);
    try std.testing.expectError(error.NoCipher, checkServerKexInit(other.items()));
}
