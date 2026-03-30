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

    // Plugin build step
    const plugins_step = b.step("plugins", "Build all plugins");

    const plugin_names = [_][]const u8{ "tiling", "stacking", "blur", "animations" };

    inline for (plugin_names) |name| {
        const plugin_lib = b.addLibrary(.{
            .name = name,
            .linkage = .dynamic,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("plugins/{s}/plugin.zig", .{name})),
                .target = target,
                .optimize = optimize,
            }),
        });
        plugin_lib.addIncludePath(b.path("include"));
        plugin_lib.linkLibC();
        b.installArtifact(plugin_lib);
        plugins_step.dependOn(&plugin_lib.step);
    }
}
