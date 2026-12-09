//! The one live link: a thread that connects to a machine over SSH, shakes
//! hands with the herdr host it runs, asks what is there, and leaves the
//! answer where the next frame can read it.
//!
//! Connecting blocks — name resolution, a TCP handshake, a key exchange, a
//! call — so it happens off the main thread. The frame that reads a finished
//! answer is the one the worker asks for, through the waker a window hands
//! out (`Context.requestFrameFromAnyThread`): nothing here polls.

const std = @import("std");
const ui = @import("nanoui").ui;
const ssh = @import("net/ssh.zig");
const host_client = @import("net/host_client.zig");
const host_ops = @import("net/host_ops.zig");

pub const Phase = enum { idle, connecting, ready, failed };

pub const max_files = 12;
pub const file_name_len = 56;

pub const Snapshot = struct {
    phase: Phase = .idle,
    host_buf: [128]u8 = undefined,
    host_len: usize = 0,
    hello_buf: [512]u8 = undefined,
    hello_len: usize = 0,
    failure_buf: [192]u8 = undefined,
    failure_len: usize = 0,
    files: [max_files][file_name_len]u8 = undefined,
    file_lens: [max_files]usize = @splat(0),
    file_dirs: [max_files]bool = @splat(false),
    file_count: usize = 0,
    /// What a keeper said it could start, as its own names.
    routes: usize = 0,

    pub fn host(self: *const Snapshot) []const u8 {
        return self.host_buf[0..self.host_len];
    }

    pub fn hello(self: *const Snapshot) []const u8 {
        return self.hello_buf[0..self.hello_len];
    }

    pub fn failure(self: *const Snapshot) []const u8 {
        return self.failure_buf[0..self.failure_len];
    }

    pub fn fileName(self: *const Snapshot, i: usize) []const u8 {
        return self.files[i][0..self.file_lens[i]];
    }
};

pub const Config = struct {
    /// How the app reaches the host. `local` is this machine itself: the same
    /// protocol answers in process, with no SSH in the way.
    kind: Kind = .ssh,
    host: []const u8,
    port: u16 = 22,
    user: []const u8 = "",
    key_path: []const u8 = "",
    /// The command a machine's home holds its host under.
    command: []const u8 = "",
    /// The home directory a local host lists (ignored over SSH: the far end
    /// knows its own).
    home: []const u8 = "/",
};

pub const Kind = enum { ssh, local };

pub const Link = struct {
    /// Published last by a worker, read first by a frame: the fields beside
    /// it are settled once this says ready or failed, and nothing writes them
    /// again until the next connect, which waits for the worker to finish.
    phase: std.atomic.Value(u8) = .init(@intFromEnum(Phase.idle)),
    snap: Snapshot = .{},
    /// Set by the view every frame: how a worker asks for the next one.
    ctx: ?*const ui.Context = null,
    worker: ?std.Thread = null,
    /// Prints what a connection found on stderr, for a link that will not
    /// come up and a person who cannot see the screen that says why.
    log: bool = false,

    pub fn setContext(self: *Link, c: *const ui.Context) void {
        self.ctx = c;
    }

    /// Whether a worker is out: a link is not started twice.
    pub fn busy(self: *Link) bool {
        return self.worker != null;
    }

    pub fn snapshot(self: *Link) Snapshot {
        const phase: Phase = @enumFromInt(self.phase.load(.acquire));
        // A worker between its fields and the flag has nothing to show yet.
        if (phase != .ready and phase != .failed) return .{ .phase = phase };
        var settled = self.snap;
        settled.phase = phase;
        return settled;
    }

    /// Starts the connection. One at a time: a link that is still working is
    /// not started twice, and its result is what the caller reads instead.
    pub fn start(self: *Link, cfg: Config) !void {
        if (self.worker) |thread| {
            thread.join();
            self.worker = null;
        }
        self.snap = .{};
        self.copy(&self.snap.host_buf, &self.snap.host_len, cfg.host);
        self.phase.store(@intFromEnum(Phase.connecting), .release);

        // The worker outlives this call, and the caller's fields are the
        // ones it edits next: the job keeps its own copies.
        const gpa = std.heap.page_allocator;
        const job = try gpa.create(Job);
        errdefer gpa.destroy(job);
        job.* = .{
            .link = self,
            .port = cfg.port,
            .host = try gpa.dupe(u8, cfg.host),
            .user = try gpa.dupe(u8, cfg.user),
            .key_path = try gpa.dupe(u8, cfg.key_path),
            .command = try gpa.dupe(u8, cfg.command),
        };
        self.worker = try std.Thread.spawn(.{}, run, .{job});
    }

    fn copy(self: *Link, dest: []u8, len: *usize, text: []const u8) void {
        _ = self;
        const n = @min(text.len, dest.len);
        @memcpy(dest[0..n], text[0..n]);
        len.* = n;
    }

    fn finish(self: *Link, done: *Snapshot) void {
        self.snap = done.*;
        self.phase.store(@intFromEnum(done.phase), .release);
        if (self.ctx) |c| ui.Context.requestFrameFromAnyThread(c);
    }

    const Job = struct {
        link: *Link,
        host: []u8,
        user: []u8,
        key_path: []u8,
        command: []u8,
        port: u16,

        fn config(self: *const Job) Config {
            return .{
                .host = self.host,
                .port = self.port,
                .user = self.user,
                .key_path = self.key_path,
                .command = self.command,
            };
        }

        fn free(self: *Job) void {
            const gpa = std.heap.page_allocator;
            gpa.free(self.host);
            gpa.free(self.user);
            gpa.free(self.key_path);
            gpa.free(self.command);
            gpa.destroy(self);
        }
    };

    fn run(job: *Job) void {
        const link = job.link;
        var snap: Snapshot = .{ .phase = .failed };
        link.copy(&snap.host_buf, &snap.host_len, job.host);

        defer job.free();
        link.connect(&snap, job.config()) catch |err| {
            link.copy(&snap.failure_buf, &snap.failure_len, @errorName(err));
            link.finish(&snap);
            if (link.log) std.debug.print("herdr: failed at {s} ({t})\n", .{ snap.host(), err });
            return;
        };
        snap.phase = .ready;
        link.finish(&snap);
        if (link.log) {
            std.debug.print("herdr: {s} · {s} · {d} files · {s}\n", .{
                @tagName(snap.phase), snap.host(), snap.file_count, snap.hello(),
            });
        }
    }

    fn connect(self: *Link, snap: *Snapshot, cfg: Config) !void {
        const gpa = std.heap.page_allocator;
        var threaded: std.Io.Threaded = .init(gpa, .{});
        defer threaded.deinit();
        const io = threaded.io();

        if (cfg.kind == .local) return self.connectLocal(snap, io, cfg);

        const key_text = try std.Io.Dir.cwd().readFileAlloc(io, cfg.key_path, gpa, .limited(64 * 1024));
        defer gpa.free(key_text);

        const host = try host_client.Client.connect(gpa, io, cfg.host, .{
            .user = cfg.user,
            .port = cfg.port,
            .auth = .{ .key = key_text },
        }, cfg.command);
        defer host.deinit();

        self.copy(&snap.hello_buf, &snap.hello_len, host.hello);
        readRoutes(snap, host);
        try readHome(snap, host);
    }

    /// This machine's own host, called in process: the hello, the keeper's
    /// answer and the home directory, through the same JSON the far end
    /// speaks. Nothing to shake hands with, nothing to authenticate.
    fn connectLocal(self: *Link, snap: *Snapshot, io: std.Io, cfg: Config) !void {
        const gpa = std.heap.page_allocator;
        const ops: host_ops.Ops = .{ .io = io, .gpa = gpa, .home = cfg.home };

        const hello = try ops.hello();
        defer gpa.free(hello);
        self.copy(&snap.hello_buf, &snap.hello_len, hello);

        const probe = try ops.keeperProbe();
        defer gpa.free(probe);
        countRoutes(snap, probe);

        const listing = ops.list(cfg.home, 0) catch |err|
            return err;
        defer gpa.free(listing);
        readEntries(snap, listing);
    }

    fn readRoutes(snap: *Snapshot, host: *host_client.Client) void {
        const probe = host.call("keeper", "probe", "{}") catch return;
        defer probe.deinit();
        if (probe.value != .object) return;
        const routes = probe.value.object.get("routes") orelse return;
        if (routes != .array) return;
        snap.routes = routes.array.items.len;
    }

    fn countRoutes(snap: *Snapshot, json: []const u8) void {
        var parsed = std.json.parseFromSlice(std.json.Value, std.heap.page_allocator, json, .{}) catch return;
        defer parsed.deinit();
        if (parsed.value != .object) return;
        const routes = parsed.value.object.get("routes") orelse return;
        if (routes != .array) return;
        snap.routes = routes.array.items.len;
    }

    /// The card shows what a person is likely to look for: the visible names
    /// first, hidden ones only to fill the row.
    fn readEntries(snap: *Snapshot, json: []const u8) void {
        var parsed = std.json.parseFromSlice(std.json.Value, std.heap.page_allocator, json, .{}) catch return;
        defer parsed.deinit();
        if (parsed.value != .object) return;
        const entries = parsed.value.object.get("entries") orelse return;
        if (entries != .array) return;

        var seen: usize = 0;
        var pass: usize = 0;
        while (pass < 2 and seen < max_files) : (pass += 1) {
            for (entries.array.items) |entry| {
                if (seen == max_files) break;
                if (entry != .object) continue;
                const name = entry.object.get("name") orelse continue;
                const kind = entry.object.get("type") orelse continue;
                if (name != .string or kind != .string) continue;
                const hidden = name.string.len != 0 and name.string[0] == '.';
                if ((pass == 0) == hidden) continue;
                const n = @min(name.string.len, file_name_len);
                @memcpy(snap.files[seen][0..n], name.string[0..n]);
                snap.file_lens[seen] = n;
                snap.file_dirs[seen] = std.mem.eql(u8, kind.string, "dir");
                seen += 1;
            }
        }
        snap.file_count = seen;
    }

    fn readHome(snap: *Snapshot, host: *host_client.Client) !void {
        const listing = try host.call("fs", "list", "{\"path\":\".\"}");
        defer listing.deinit();
        if (listing.value != .object) return;
        const entries = listing.value.object.get("entries") orelse return;
        if (entries != .array) return;
        var seen: usize = 0;
        for (entries.array.items) |entry| {
            if (seen == max_files) break;
            if (entry != .object) continue;
            const name = entry.object.get("name") orelse continue;
            const kind = entry.object.get("type") orelse continue;
            if (name != .string or kind != .string) continue;
            const n = @min(name.string.len, file_name_len);
            @memcpy(snap.files[seen][0..n], name.string[0..n]);
            snap.file_lens[seen] = n;
            snap.file_dirs[seen] = std.mem.eql(u8, kind.string, "dir");
            seen += 1;
        }
        snap.file_count = seen;
    }
};

test "a snapshot hands back only what it holds" {
    var snap: Snapshot = .{};
    snap.host_buf[0] = 'h';
    snap.host_len = 1;
    try std.testing.expectEqualStrings("h", snap.host());
    try std.testing.expectEqualStrings("", snap.hello());
    try std.testing.expectEqual(@as(usize, 0), snap.file_count);
}

test "an ssh failure is a failure the frame can show" {
    const LinkError = ssh.Error;
    const named = @errorName(LinkError.LinkLost);
    try std.testing.expectEqualStrings("LinkLost", named);
}
