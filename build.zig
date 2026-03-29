const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const wlroots_dep = b.dependency("wlroots", .{
        .target = target,
        .optimize = optimize,
    });

    const wayland_dep = b.dependency("wayland", .{
        .target = target,
        .optimize = optimize,
    });

    const xkbcommon_dep = b.dependency("xkbcommon", .{
        .target = target,
        .optimize = optimize,
    });

    const pixman_dep = b.dependency("pixman", .{
        .target = target,
        .optimize = optimize,
    });

    const exe = b.addExecutable(.{
        .name = "wavo",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    exe.root_module.addImport("wlroots", wlroots_dep.module("wlroots"));
    exe.root_module.addImport("wayland", wayland_dep.module("wayland"));
    exe.root_module.addImport("xkbcommon", xkbcommon_dep.module("xkbcommon"));
    exe.root_module.addImport("pixman", pixman_dep.module("pixman"));

    exe.linkSystemLibrary("wayland-server");
    exe.linkSystemLibrary("wlroots");
    exe.linkSystemLibrary("GL");
    exe.linkSystemLibrary("libinput");
    exe.linkSystemLibrary("drm");
    exe.linkLibC();

    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());

    const run_step = b.step("run", "Run the compositor");
    run_step.dependOn(&run_cmd.step);

    const main_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&main_tests.step);
}
