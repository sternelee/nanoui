//! Checks the connection from the command line, against a real sshd:
//!
//!   zig build probe -- exec <host> <port> <user> <keyfile> <command...>
//!   zig build probe -- host <host> <port> <user> <keyfile> <host-command...>
//!
//! `exec` prints what the remote command printed, its exit status, and how
//! the host key looked. `host` shakes hands with a herdr host instead, then
//! asks it what files are in a directory and what agents it can start. Both
//! exit non-zero when anything went wrong.
const std = @import("std");
const Io = std.Io;
const ssh = @import("net/ssh.zig");
const channel = @import("net/ssh_channel.zig");
const host_client = @import("net/host_client.zig");
const host_ops = @import("net/host_ops.zig");

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    // `local`: this machine's own host, the way the app calls it. No SSH.
    if (args.len >= 2 and std.mem.eql(u8, args[1], "local")) {
        const io0 = init.io;
        const home = if (args.len >= 3) args[2] else "/";
        const ops: host_ops.Ops = .{ .io = io0, .gpa = gpa, .home = home };
        const hello = try ops.hello();
        defer gpa.free(hello);
        std.debug.print("hello: {s}\n", .{hello});
        const routes = try ops.keeperProbe();
        defer gpa.free(routes);
        std.debug.print("keeper.probe: {s}\n", .{routes});
        const listing = ops.list(home, 0) catch |err| {
            std.debug.print("fs.list failed: {t}\n", .{err});
            return 1;
        };
        defer gpa.free(listing);
        var parsed = try std.json.parseFromSlice(std.json.Value, gpa, listing, .{});
        defer parsed.deinit();
        const entries = parsed.value.object.get("entries").?;
        std.debug.print("fs.list: {d} entries\n", .{entries.array.items.len});
        for (entries.array.items, 0..) |entry, i| {
            if (i == 5) break;
            std.debug.print("  {s} ({s})\n", .{ entry.object.get("name").?.string, entry.object.get("type").?.string });
        }
        return 0;
    }
    if (args.len < 7) {
        std.debug.print("usage: {s} exec|host <host> <port> <user> <keyfile> <command...>\n", .{args[0]});
        return 2;
    }
    const mode = args[1];
    const host = args[2];
    const port = std.fmt.parseInt(u16, args[3], 10) catch return 2;
    const user = args[4];
    const io0 = init.io;
    const key_text = Io.Dir.cwd().readFileAlloc(io0, args[5], gpa, .limited(256 * 1024)) catch |err| {
        std.debug.print("cannot read {s}: {t}\n", .{ args[5], err });
        return 2;
    };
    defer gpa.free(key_text);

    var command: std.ArrayList(u8) = .empty;
    defer command.deinit(gpa);
    for (args[6..], 0..) |part, i| {
        if (i != 0) try command.append(gpa, ' ');
        try command.appendSlice(gpa, part);
    }

    @import("net/ssh_wire.zig").trace = init.minimal.environ.getPosix("HERDR_TRACE") != null;
    var threaded: Io.Threaded = .init(gpa, .{});
    const io = threaded.io();

    if (std.mem.eql(u8, mode, "host")) return hostRound(gpa, io, host, port, user, key_text, command.items);

    const client = ssh.Client.exec(gpa, io, host, .{
        .user = user,
        .port = port,
        .auth = .{ .key = key_text },
    }, command.items) catch |err| {
        std.debug.print("ssh: {t}\n", .{err});
        return 1;
    };
    defer client.deinit();

    std.debug.print("host key: {d} bytes\n", .{ssh.hostKeyBlob(client).len});

    var buf: [32 * 1024]u8 = undefined;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    while (true) {
        const n = channel.read(client, &buf) catch |err| {
            std.debug.print("read: {t}\n", .{err});
            return 1;
        };
        if (n == 0) break;
        try out.appendSlice(gpa, buf[0..n]);
    }

    std.debug.print("--- stdout ({d} bytes) ---\n{s}--- end ---\n", .{ out.items.len, out.items });
    if (client.channel.stderr().len > 0)
        std.debug.print("stderr: {s}\n", .{client.channel.stderr()});
    std.debug.print("exit: {?d}\n", .{client.channel.exit_status});
    return if ((client.channel.exit_status orelse 1) == 0) 0 else 1;
}

/// The real thing: the frames a phone will use, against a host on the far end.
fn hostRound(
    gpa: std.mem.Allocator,
    io: Io,
    host: []const u8,
    port: u16,
    user: []const u8,
    key_text: []const u8,
    command: []const u8,
) !u8 {
    const client = host_client.Client.connect(gpa, io, host, .{
        .user = user,
        .port = port,
        .auth = .{ .key = key_text },
    }, command) catch |err| {
        std.debug.print("host: {t}\n", .{err});
        return 1;
    };
    defer client.deinit();
    std.debug.print("hello: {s}\n", .{client.hello});
    std.debug.print("fs offered: {} keeper offered: {}\n", .{ client.offers("fs"), client.offers("keeper") });

    const home = client.call("fs", "list", "{\"path\":\".\"}") catch |err| {
        std.debug.print("fs.list: {t} ({s})\n", .{ err, client.errorText() });
        return 1;
    };
    defer home.deinit();
    const entries = home.value.object.get("entries").?;
    std.debug.print("fs.list: {d} entries\n", .{entries.array.items.len});
    for (entries.array.items[0..@min(5, entries.array.items.len)]) |entry| {
        std.debug.print("  {s} {s}\n", .{ entry.object.get("type").?.string, entry.object.get("name").?.string });
    }

    const probe = client.call("keeper", "probe", "{}") catch |err| {
        std.debug.print("keeper.probe: {t} ({s})\n", .{ err, client.errorText() });
        return 1;
    };
    defer probe.deinit();
    std.debug.print("keeper.probe: {f}\n", .{std.json.fmt(probe.value, .{})});

    const missing = client.call("fs", "list", "{\"path\":\"/no/such/dir\"}") catch |err| {
        std.debug.print("expected refusal: {t} ({s})\n", .{ err, client.errorText() });
        return 0;
    };
    missing.deinit();
    std.debug.print("error: a bad path was accepted\n", .{});
    return 1;
}
