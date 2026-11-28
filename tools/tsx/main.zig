//! `nui-tsx App.tsx src/generated.zig`: a TSX view compiled to Zig, at build
//! time. No JavaScript runtime is involved: the app it belongs to is Zig.
const std = @import("std");
const parse = @import("parse.zig");
const ast = @import("ast.zig");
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
    const unit = compileUnit(&x, src, std.fs.path.basename(input), where) catch |err| switch (err) {
        error.Syntax => {
            std.debug.print("{s}:{d}: {s}\n", .{ input, x.line, x.msg });
            return 1;
        },
        else => return err,
    };
    std.Io.Dir.cwd().writeFile(io, .{ .sub_path = output, .data = unit.code }) catch |err| {
        std.debug.print("{s}: {s}\n", .{ output, @errorName(err) });
        return 1;
    };
    // A `.tsx` this one imports is a unit of its own, written beside the
    // output; the view above calls it through `@import`.
    const out_dir = std.fs.path.dirname(output) orelse ".";
    for (unit.parts) |part| {
        const part_in = try std.fmt.allocPrint(a, "{s}{s}{s}.tsx", .{ where.dir orelse ".", std.fs.path.sep_str, part.alias });
        const part_out = try std.fmt.allocPrint(a, "{s}{s}{s}.zig", .{ out_dir, std.fs.path.sep_str, part.alias });
        const pw = places(io, init.environ_map, a, part_in, part_out) catch |err| {
            std.debug.print("{s}: {s}\n", .{ part_in, @errorName(err) });
            return 1;
        };
        const part_name = try std.fmt.allocPrint(a, "{s}.tsx", .{part.alias});
        const code = emit.generate(&x, part.program, part_name, .{
            .prefix = pw.prefix,
            .dir = pw.dir,
            .io = io,
            .parts = true,
        }, &.{}) catch |err| switch (err) {
            error.Syntax => {
                std.debug.print("{s}:{d}: {s}\n", .{ part_in, x.line, x.msg });
                return 1;
            },
            else => return err,
        };
        std.Io.Dir.cwd().writeFile(io, .{ .sub_path = part_out, .data = code }) catch |err| {
            std.debug.print("{s}: {s}\n", .{ part_out, @errorName(err) });
            return 1;
        };
    }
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

/// A view, and the files it imports: `code` is the view's Zig, and each part
/// is a `.tsx` beside it, to be compiled to a `.zig` beside the output.
pub const Unit = struct { code: []const u8, parts: []const emit.Part = &.{} };

/// A TSX source as a Zig source, told where the .tsx is: `where.prefix` is
/// how its directory is written from the output file's, `where.dir` what a
/// picture's `src` is resolved against, and `name` the file it came from.
pub fn compileWhere(x: *diag.Ctx, src: []const u8, name: []const u8, where: Where) ![]const u8 {
    return (try compileUnit(x, src, name, where)).code;
}

/// The same, and the files it imports read and parsed: `import { X } from
/// "./board"` names a `.tsx` beside this one, whose components are compiled
/// into a unit of their own and called qualified here.
pub fn compileUnit(x: *diag.Ctx, src: []const u8, name: []const u8, where: Where) !Unit {
    var p = try parse.Parser.init(x, src);
    const prog = try parse.program(&p);
    var parts: std.ArrayList(emit.Part) = .empty;
    for (prog.imports) |imp| {
        if (std.mem.eql(u8, imp.path, "nanoui")) continue;
        if (std.mem.endsWith(u8, imp.path, ".zig")) continue;
        const dir = where.dir orelse ".";
        const rel = if (std.mem.startsWith(u8, imp.path, "./")) imp.path[2..] else imp.path;
        const file = try std.fmt.allocPrint(x.a, "{s}/{s}.tsx", .{ dir, rel });
        const io = where.io orelse return x.fail(imp.line, "a view that imports another one needs to be compiled by the command", .{});
        const src_part = std.Io.Dir.cwd().readFileAlloc(io, file, x.a, .limited(4 << 20)) catch
            return x.fail(imp.line, "'{s}' can't be read: {s}", .{ file, "no such file" });
        var pp = try parse.Parser.init(x, src_part);
        const child = try parse.program(&pp);
        const base = std.fs.path.basename(rel);
        try parts.append(x.a, .{ .alias = base, .names = imp.names, .program = child, .line = imp.line });
    }
    return .{ .code = try emit.generate(x, prog, name, where, parts.items), .parts = parts.items };
}
