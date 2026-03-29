const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const wlroots_dep = b.dependency("wlroots", .{});

    const exe = b.addExecutable(.{
        .name = "wavo",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    exe.root_module.addImport("wlroots", wlroots_dep.module("wlroots"));

    exe.linkSystemLibrary("wayland-server");
    exe.linkSystemLibrary("wlroots-0.20");
    exe.linkSystemLibrary("GL");
    exe.linkSystemLibrary("libinput");
    exe.linkSystemLibrary("drm");
    exe.linkLibC();

    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());

    const run_step = b.step("run", "Run the compositor");
    run_step.dependOn(&run_cmd.step);
}
