//! `nui-tsx App.tsx src/generated.zig`: a TSX view compiled to Zig, at build
//! time. No JavaScript runtime is involved: the app it belongs to is Zig.
const std = @import("std");
const parse = @import("parse.zig");
const emit = @import("emit.zig");

/// The compiler's pieces, for a test that compiles a view of its own
/// (`@import("tsx").compile`).
pub const diag = @import("diag.zig");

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
    const code = compile(&x, src, std.fs.path.basename(input)) catch |err| switch (err) {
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

/// A TSX source as a Zig source: the whole compiler, for `main` and for tests.
pub fn compile(x: *diag.Ctx, src: []const u8, name: []const u8) ![]const u8 {
    var p = try parse.Parser.init(x, src);
    const prog = try parse.program(&p);
    return emit.generate(x, prog, name);
}
