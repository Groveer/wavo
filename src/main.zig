const std = @import("std");
const Server = @import("server.zig").Server;
const wlr = @import("wlroots");

pub fn main() anyerror!void {
    wlr.log.init(.debug, null);
    var server: Server = undefined;
    try Server.init(&server);
    defer server.deinit();

    var buf: [11]u8 = undefined;
    const socket = try server.wl_server.addSocketAuto(&buf);

    // 启动子进程（如果提供命令）
    if (std.os.argv.len >= 2) {
        const cmd = std.mem.span(std.os.argv[1]);
        var child = std.process.Child.init(&[_][]const u8{ "/bin/sh", "-c", cmd }, std.heap.c_allocator);
        var env_map = try std.process.getEnvMap(std.heap.c_allocator);
        defer env_map.deinit();
        try env_map.put("WAYLAND_DISPLAY", socket);
        child.env_map = &env_map;
        try child.spawn();
    }

    try server.backend.start();
    std.log.info("Running compositor on WAYLAND_DISPLAY={s}", .{socket});
    server.run();
}
