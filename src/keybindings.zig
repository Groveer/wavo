const std = @import("std");
const xkb = @import("xkbcommon");
const wlr = @import("wlroots");
const Config = @import("config.zig").Config;

pub const Keybindings = struct {
    bindings: std.StringHashMapUnmanaged([]const u8),

    const Self = @This();

    pub fn init(allocator: std.mem.Allocator, config: Config) !Self {
        var self: Self = .{ .bindings = .{} };
        var iter = config.keybindings.iterator();
        while (iter.next()) |entry| {
            try self.bindings.put(allocator, entry.key_ptr.*, entry.value_ptr.*);
        }
        return self;
    }

    pub fn deinit(self: *Self, allocator: std.mem.Allocator) void {
        self.bindings.deinit(allocator);
    }

    pub fn match(self: *Self, keysym: xkb.Keysym, modifiers: wlr.Keyboard.ModifierMask) ?[]const u8 {
        _ = self; // 暂时未使用，但保留函数签名
        // 简化版匹配
        if (modifiers.alt) {
            switch (@intFromEnum(keysym)) {
                xkb.Keysym.Return => return "exec kitty",
                xkb.Keysym.q => return "close",
                xkb.Keysym.j => return "focus-next",
                xkb.Keysym.k => return "focus-prev",
                xkb.Keysym.f => return "fullscreen",
                xkb.Keysym.Escape => return "exit",
                else => {},
            }
        }
        return null;
    }
};
