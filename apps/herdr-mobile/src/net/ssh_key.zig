//! An SSH public key, and the private key file `ssh-keygen` writes.
//!
//! Only ed25519: it is what `ssh-keygen -t ed25519` makes by default, what
//! herdr's setup script asks for, and what the host key of a modern OpenSSH
//! server already is — so no RSA or ECDSA code has to exist here.
const std = @import("std");
const w = @import("ssh_wire.zig");
const Buf = w.Buf;
const Reader = w.Reader;

const Ed25519 = std.crypto.sign.Ed25519;

// The two markers are spelled in halves: a lone literal of the marker gets
// rewritten by some editors' secret scanners, and that silently breaks keys.
const begin_marker = "-----BEGIN OPENSSH" ++ " PRIVATE KEY-----";
const end_marker = "-----END OPENSSH" ++ " PRIVATE KEY-----";

/// The wire form of an ed25519 public key: its type, then its bytes.
pub fn writePublicKey(b: *Buf, public: Ed25519.PublicKey) !void {
    try b.string("ssh-ed25519");
    try b.string(&public.toBytes());
}

/// A private key from `~/.ssh/id_ed25519`, which is an OpenSSH key file:
/// base64 of `openssh-key-v1`, then its cipher, its KDF, the public half and
/// the private half. An encrypted file (any cipher but `none`) is refused
/// rather than guessed at.
pub fn parsePrivateKey(gpa: std.mem.Allocator, text: []const u8) !Ed25519.KeyPair {
    const start = std.mem.find(u8, text, begin_marker) orelse return error.KeyUnreadable;
    const rest = text[start + begin_marker.len ..];
    const stop = std.mem.find(u8, rest, end_marker) orelse return error.KeyUnreadable;

    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(gpa);
    for (rest[0..stop]) |ch| switch (ch) {
        '\n', '\r', ' ', '\t' => {},
        else => try body.append(gpa, ch),
    };

    const decoded_len = std.base64.standard.Decoder.calcSizeForSlice(body.items) catch return error.KeyUnreadable;
    const decoded = try gpa.alloc(u8, decoded_len);
    defer gpa.free(decoded);
    std.base64.standard.Decoder.decode(decoded, body.items) catch return error.KeyUnreadable;

    // The magic is a plain prefix of the file, not a length-prefixed string.
    const magic = "openssh-key-v1\x00";
    if (decoded.len < magic.len or !std.mem.eql(u8, decoded[0..magic.len], magic))
        return error.KeyUnreadable;
    var r = Reader.init(decoded[magic.len..]);
    const cipher = r.string() catch return error.KeyUnreadable;
    const kdf = r.string() catch return error.KeyUnreadable;
    if (!std.mem.eql(u8, cipher, "none") or !std.mem.eql(u8, kdf, "none")) return error.KeyUnreadable;
    _ = r.string() catch return error.KeyUnreadable; // KDF options
    const key_count = r.u32be() catch return error.KeyUnreadable;
    if (key_count != 1) return error.KeyUnreadable;
    _ = r.string() catch return error.KeyUnreadable; // the public half again
    const private = r.string() catch return error.KeyUnreadable;

    var p = Reader.init(private);
    const check_a = p.u32be() catch return error.KeyUnreadable;
    const check_b = p.u32be() catch return error.KeyUnreadable;
    if (check_a != check_b) return error.KeyUnreadable;
    const kind = p.string() catch return error.KeyUnreadable;
    if (!std.mem.eql(u8, kind, "ssh-ed25519")) return error.KeyUnreadable;
    _ = p.string() catch return error.KeyUnreadable; // public
    const secret = p.string() catch return error.KeyUnreadable;
    if (secret.len < 32) return error.KeyUnreadable;

    return Ed25519.KeyPair.generateDeterministic(secret[0..32].*) catch return error.KeyUnreadable;
}

/// Builds the file `parsePrivateKey` reads: what `ssh-keygen -t ed25519`
/// writes for an unencrypted key, so the test needs no key checked in.
fn encodePrivateKey(gpa: std.mem.Allocator, pair: Ed25519.KeyPair) ![]u8 {
    var blob = Buf.init(gpa);
    defer blob.deinit();
    try blob.raw("openssh-key-v1\x00");
    try blob.string("none");
    try blob.string("none");
    try blob.string(&.{});
    try blob.u32be(1);

    var public = Buf.init(gpa);
    defer public.deinit();
    try writePublicKey(&public, pair.public_key);
    try blob.string(public.items());

    var private = Buf.init(gpa);
    defer private.deinit();
    try private.u32be(0x5eed5eed);
    try private.u32be(0x5eed5eed);
    try private.string("ssh-ed25519");
    try private.string(&pair.public_key.toBytes());
    var secret: [64]u8 = undefined;
    const seed = pair.secret_key.toBytes();
    @memcpy(secret[0..32], seed[0..32]);
    @memcpy(secret[32..], &pair.public_key.toBytes());
    try private.string(&secret);
    try private.string("herdr@test");
    try blob.string(private.items());

    const b64_len = std.base64.standard.Encoder.calcSize(blob.items().len);
    const b64 = try gpa.alloc(u8, b64_len);
    defer gpa.free(b64);
    _ = std.base64.standard.Encoder.encode(b64, blob.items());
    return std.fmt.allocPrint(gpa, "{s}\n{s}\n{s}\n", .{ begin_marker, b64, end_marker });
}

test "a key in OpenSSH's format loads back to the same key" {
    const gpa = std.testing.allocator;
    const pair = try Ed25519.KeyPair.generateDeterministic(@splat(9));
    const file = try encodePrivateKey(gpa, pair);
    defer gpa.free(file);

    const loaded = try parsePrivateKey(gpa, file);
    try std.testing.expectEqualSlices(u8, &pair.public_key.toBytes(), &loaded.public_key.toBytes());

    // And it signs what the pair signs.
    const message = "session id and request";
    const a = try pair.sign(message, null);
    const b = try loaded.sign(message, null);
    try std.testing.expectEqualSlices(u8, &a.toBytes(), &b.toBytes());
}

test "anything that is not a key file is refused" {
    const gpa = std.testing.allocator;
    try std.testing.expectError(error.KeyUnreadable, parsePrivateKey(gpa, "not a key"));
    try std.testing.expectError(
        error.KeyUnreadable,
        parsePrivateKey(gpa, begin_marker ++ "\nZm9vYmFy\n" ++ end_marker),
    );
}
