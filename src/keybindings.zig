const std = @import("std");
const types = @import("types.zig");

pub const KeyBinding = struct {
    modifiers: types.Modifiers,
    key: u32,
    command: []const u8,
};

pub const KeyBindingManager = struct {
    bindings: std.ArrayListUnmanaged(KeyBinding) = .{},
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) KeyBindingManager {
        return .{
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *KeyBindingManager) void {
        for (self.bindings.items) |binding| {
            self.allocator.free(binding.command);
        }
        self.bindings.deinit(self.allocator);
    }

    pub fn parseBinding(self: *KeyBindingManager, combo: []const u8, command: []const u8) !void {
        var modifiers: types.Modifiers = .{
            .shift = false,
            .caps_lock = false,
            .ctrl = false,
            .alt = false,
            .super = false,
        };
        var key: u32 = 0;

        var parts = std.mem.splitAny(u8, combo, "+");
        while (parts.next()) |part| {
            const trimmed = std.mem.trim(u8, part, " ");
            if (std.mem.eql(u8, trimmed, "Super")) {
                modifiers.super = true;
            } else if (std.mem.eql(u8, trimmed, "Ctrl")) {
                modifiers.ctrl = true;
            } else if (std.mem.eql(u8, trimmed, "Alt")) {
                modifiers.alt = true;
            } else if (std.mem.eql(u8, trimmed, "Shift")) {
                modifiers.shift = true;
            } else {
                key = parseKey(trimmed);
            }
        }

        if (key == 0) return error.InvalidKey;

        const command_copy = try self.allocator.dupe(u8, command);
        try self.bindings.append(self.allocator, .{
            .modifiers = modifiers,
            .key = key,
            .command = command_copy,
        });
    }

    fn parseKey(key_name: []const u8) u32 {
        const keys = struct {
            const Return: u32 = 0xff0d;
            const Tab: u32 = 0xff09;
            const Escape: u32 = 0xff1b;
            const Space: u32 = 0x0020;
            const Left: u32 = 0xff51;
            const Up: u32 = 0xff52;
            const Right: u32 = 0xff53;
            const Down: u32 = 0xff54;
            const F1: u32 = 0xffbe;
            const F2: u32 = 0xffbf;
            const F3: u32 = 0xffc0;
            const F4: u32 = 0xffc1;
            const F5: u32 = 0xffc2;
            const F6: u32 = 0xffc3;
            const F7: u32 = 0xffc4;
            const F8: u32 = 0xffc5;
            const F9: u32 = 0xffc6;
            const F10: u32 = 0xffc7;
            const F11: u32 = 0xffc8;
            const F12: u32 = 0xffc9;
        };

        if (std.mem.eql(u8, key_name, "Return")) return keys.Return;
        if (std.mem.eql(u8, key_name, "Tab")) return keys.Tab;
        if (std.mem.eql(u8, key_name, "Escape")) return keys.Escape;
        if (std.mem.eql(u8, key_name, "Space")) return keys.Space;
        if (std.mem.eql(u8, key_name, "Left")) return keys.Left;
        if (std.mem.eql(u8, key_name, "Up")) return keys.Up;
        if (std.mem.eql(u8, key_name, "Right")) return keys.Right;
        if (std.mem.eql(u8, key_name, "Down")) return keys.Down;

        // F1-F12
        if (key_name.len == 2 and key_name[0] == 'F') {
            const num = key_name[1] - '0';
            if (num >= 1 and num <= 9) {
                return keys.F1 + @as(u32, num - 1);
            }
        }

        // Single letters a-z
        if (key_name.len == 1 and key_name[0] >= 'a' and key_name[0] <= 'z') {
            return @as(u32, key_name[0]) - 'a' + 0x0061;
        }
        // Single letters A-Z
        if (key_name.len == 1 and key_name[0] >= 'A' and key_name[0] <= 'Z') {
            return @as(u32, key_name[0]) - 'A' + 0x0041;
        }
        // Digits 0-9
        if (key_name.len == 1 and key_name[0] >= '0' and key_name[0] <= '9') {
            return @as(u32, key_name[0]) - '0' + 0x0030;
        }

        return 0;
    }

    pub fn matchBinding(self: *KeyBindingManager, modifiers: types.Modifiers, key: u32) ?[]const u8 {
        for (self.bindings.items) |binding| {
            if (binding.key == key and
                binding.modifiers.shift == modifiers.shift and
                binding.modifiers.ctrl == modifiers.ctrl and
                binding.modifiers.alt == modifiers.alt and
                binding.modifiers.super == modifiers.super)
            {
                return binding.command;
            }
        }
        return null;
    }
};

pub const CommandHandler = struct {
    handlers: std.StringHashMapUnmanaged(*const fn ([]const u8, ?*anyopaque) void) = .{},
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) CommandHandler {
        return .{
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *CommandHandler) void {
        self.handlers.deinit(self.allocator);
    }

    pub fn register(self: *CommandHandler, name: []const u8, handler: *const fn ([]const u8, ?*anyopaque) void) !void {
        const name_copy = try self.allocator.dupe(u8, name);
        try self.handlers.put(self.allocator, name_copy, handler);
    }

    pub fn execute(self: *CommandHandler, command: []const u8, context: ?*anyopaque) void {
        // Handle "exec" command for spawning processes
        if (std.mem.startsWith(u8, command, "exec ")) {
            const args = command[5..];
            spawnProcess(args) catch {};
            return;
        }

        // Find command name and arguments
        var iter = std.mem.splitAny(u8, command, " ");
        const cmd_name = iter.next() orelse return;
        const args_str = if (iter.next()) |a| a else "";

        if (self.handlers.get(cmd_name)) |handler| {
            handler(args_str, context);
        }
    }

    fn spawnProcess(args: []const u8) !void {
        var iter = std.mem.splitAny(u8, args, " ");
        const argv0 = iter.next() orelse return;

        const pid = try std.posix.fork();
        if (pid == 0) {
            _ = std.posix.setsid();
            const path = try std.heap.c_allocator.dupeZ(u8, argv0);
            defer std.heap.c_allocator.free(path);
            const result = std.c.system(path);
            _ = result;
            std.posix.exit(0);
        }
    }
};
