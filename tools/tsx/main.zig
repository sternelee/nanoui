//! `nui-tsx App.tsx src/generated.zig`: a TSX view compiled to Zig, at build
//! time. No JavaScript runtime is involved: the app it belongs to is Zig.
const std = @import("std");
const parse = @import("parse.zig");
const emit = @import("emit.zig");

/// The compiler's pieces, for a test that compiles a view of its own
/// (`@import("tsx").compile`).
pub const diag = @import("diag.zig");
pub const Where = emit.Where;

const usage =
    \\usage: nui-tsx <input.tsx> <output.zig>
    \\
;

pub fn main(init: std.process.Init) !u8 {
    const a = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 3) {
        std.debug.print("{s}", .{usage});
        return 2;
    }
    const input = args[1];
    const output = args[2];
    const src = std.Io.Dir.cwd().readFileAlloc(io, input, a, .limited(4 << 20)) catch |err| {
        std.debug.print("{s}: {s}\n", .{ input, @errorName(err) });
        return 1;
    };
    var x: diag.Ctx = .{ .a = a };
    const where = places(io, init.environ_map, a, input, output) catch |err| {
        std.debug.print("{s}: {s}\n", .{ input, @errorName(err) });
        return 1;
    };
    const code = compileWhere(&x, src, std.fs.path.basename(input), where) catch |err| switch (err) {
        error.Syntax => {
            std.debug.print("{s}:{d}: {s}\n", .{ input, x.line, x.msg });
            return 1;
        },
        else => return err,
    };
    std.Io.Dir.cwd().writeFile(io, .{ .sub_path = output, .data = code }) catch |err| {
        std.debug.print("{s}: {s}\n", .{ output, @errorName(err) });
        return 1;
    };
    return 0;
}

/// Where the .tsx is, from the output file's point of view: the two are made
/// absolute first, because the output may be written into another directory
/// (`nui-tsx src/App.tsx build/gen.zig`), and an `@embedFile` is read from the
/// file it is written in.
fn places(io: std.Io, env: *const std.process.Environ.Map, a: std.mem.Allocator, input: []const u8, output: []const u8) !Where {
    const cwd = try std.process.currentPathAlloc(io, a);
    const input_abs = if (std.fs.path.isAbsolute(input)) input else try std.fs.path.join(a, &.{ cwd, input });
    const output_abs = if (std.fs.path.isAbsolute(output)) output else try std.fs.path.join(a, &.{ cwd, output });
    const input_dir = std.fs.path.dirname(input_abs) orelse cwd;
    const output_dir = std.fs.path.dirname(output_abs) orelse cwd;
    const rel = try std.fs.path.relativeAlloc(a, cwd, env, output_dir, input_dir);
    const same = rel.len == 0 or std.mem.eql(u8, rel, ".");
    return .{
        .prefix = if (same) "" else try std.fmt.allocPrint(a, "{s}{s}", .{ rel, std.fs.path.sep_str }),
        // As the command line wrote it: `src` is resolved against the .tsx.
        .dir = std.fs.path.dirname(input) orelse ".",
        .io = io,
    };
}

/// A TSX source as a Zig source: the whole compiler, for `main` and for tests.
pub fn compile(x: *diag.Ctx, src: []const u8, name: []const u8) ![]const u8 {
    return compileWhere(x, src, name, .{});
}

/// A TSX source as a Zig source, told where the .tsx is: `where.prefix` is
/// how its directory is written from the output file's, `where.dir` what a
/// picture's `src` is resolved against, and `name` the file it came from.
pub fn compileWhere(x: *diag.Ctx, src: []const u8, name: []const u8, where: Where) ![]const u8 {
    var p = try parse.Parser.init(x, src);
    const prog = try parse.program(&p);
    return emit.generate(x, prog, name, where);
}
