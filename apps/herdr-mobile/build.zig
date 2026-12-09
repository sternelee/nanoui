const std = @import("std");

const name = "herdr-mobile";
const bundle_id = "dev.nanoui.herdrmobile";
const app_name = "herdr";

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const portable = b.option(bool, "portable", "nanoui's own text and CPU renderer on macOS too") orelse false;
    const dep = b.dependency("nanoui", .{ .target = target, .optimize = optimize, .portable = portable });
    const nanoui = dep.module("nanoui");

    const module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "nanoui", .module = nanoui }},
    });

    const android = target.result.abi.isAndroid();
    const ios = target.result.os.tag == .ios;

    if (android) {
        // A NativeActivity APK: `zig build -Dtarget=aarch64-linux-android`,
        // then `zig build run` on the device adb sees.
        const apk_mod = @import("nanoui").android;
        const lib = apk_mod.library(b, .{ .name = name, .root_module = module, .nanoui = nanoui });
        const opts: apk_mod.Options = .{ .name = app_name, .id = bundle_id };
        const apk = apk_mod.apk(b, lib, opts);
        b.getInstallStep().dependOn(&b.addInstallFileWithDir(apk, .prefix, b.fmt("android/{s}.apk", .{app_name})).step);
        const run_apk = apk_mod.runOnDevice(b, apk, opts, dep.path("."));
        run_apk.addPassthruArgs();
        b.step("run", "Run herdr mobile on the device adb sees").dependOn(&run_apk.step);
    } else {
        const exe = b.addExecutable(.{ .name = name, .root_module = module });
        exe.use_llvm = true;
        // herdr mobile draws every pixel of its UI itself; it never shows a
        // webview, so WebKit is not even loaded.
        exe.dead_strip_dylibs = true;
        if (ios) {
            // A bundle for the simulator, or a device with `.sign`.
            const bundle_mod = @import("nanoui").ios;
            const opts: bundle_mod.Options = .{ .name = app_name, .id = bundle_id, .version = "0.1.0" };
            const bundle = bundle_mod.app(b, exe, opts);
            b.getInstallStep().dependOn(&b.addInstallDirectory(.{
                .source_dir = bundle,
                .install_dir = .prefix,
                .install_subdir = b.fmt("ios/{s}.app", .{app_name}),
            }).step);
            const run_sim = bundle_mod.runInSimulator(b, bundle, opts, dep.path("."));
            run_sim.addPassthruArgs();
            b.step("run", "Run herdr mobile in the booted Simulator").dependOn(&run_sim.step);
        } else {
            b.installArtifact(exe);
            const run = b.addRunArtifact(exe);
            run.addPassthruArgs();
            b.step("run", "Run herdr mobile").dependOn(&run.step);
        }
    }

    const filters = b.option([]const []const u8, "test-filter", "Run only tests with this in their name") orelse &.{};
    const tests = b.addTest(.{ .filters = filters, .root_module = b.createModule(.{
        .root_source_file = b.path("src/tests.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "nanoui", .module = nanoui }},
    }) });
    tests.use_llvm = true;
    b.step("test", "Run the tests").dependOn(&b.addRunArtifact(tests).step);

    // `zig build probe -- host port user keyfile command...` speaks SSH to a
    // real machine, which no unit test can: the only way to know the client
    // is right is to run something on the far side and read what it said.
    const probe = b.addExecutable(.{ .name = "ssh-probe", .root_module = b.createModule(.{
        .root_source_file = b.path("src/probe.zig"),
        .target = target,
        .optimize = optimize,
    }) });
    const host_ref = b.addExecutable(.{
        .name = "herdr-host-ref",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/host_ref.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    b.installArtifact(host_ref);

    const run_probe = b.addRunArtifact(probe);
    run_probe.addPassthruArgs();
    b.step("probe", "Run the SSH client against a machine").dependOn(&run_probe.step);
}
