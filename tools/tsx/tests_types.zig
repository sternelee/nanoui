//! `examples/tsx/nanoui.d.ts`: the declarations an editor reads, kept honest
//! against the compiler that is the real one. `Types.tsx` uses every element
//! and every prop the file declares, so a prop promised there and refused here
//! fails, and an element the compiler has and the file does not is named.
const std = @import("std");
const testing = std.testing;
const harness = @import("harness.zig");
const compiler = @import("main.zig");
const emit_jsx = @import("emit_jsx.zig");

const Case = harness.Case;
/// The two files are the app's, outside this package: read them where they lie,
/// from the root `zig build` runs in.
fn read(name: []const u8) ![]const u8 {
    return std.Io.Dir.cwd().readFileAlloc(std.testing.io, name, testing.allocator, .limited(1 << 20));
}

test "every prop the declarations promise is one the compiler takes" {
    const types_src = try read("examples/tsx/Types.tsx");
    defer testing.allocator.free(types_src);
    var case = Case.init();
    defer case.arena.deinit();
    var x = case.ctx();
    _ = compiler.compile(&x, types_src, "Types.tsx") catch |err| {
        std.debug.print("\nTypes.tsx: {s}: {s}\n", .{ @errorName(err), x.msg });
        return err;
    };
}

test "every element the compiler has is declared" {
    const dts = try read("examples/tsx/nanoui.d.ts");
    defer testing.allocator.free(dts);
    for (emit_jsx.builtins) |entry| {
        const wanted = try std.fmt.allocPrint(testing.allocator, "function {s}(", .{entry.name});
        defer testing.allocator.free(wanted);
        if (std.mem.indexOf(u8, dts, wanted) == null) {
            std.debug.print("\n<{s}>: the compiler has it and nanoui.d.ts does not\n", .{entry.name});
            return error.TestUnexpectedResult;
        }
    }
}
