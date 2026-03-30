const std = @import("std");

const c = @cImport({
    @cInclude("dlfcn.h");
});

pub const Plugin = struct {
    name: []const u8,
    version: []const u8,
    handle: ?*anyopaque,
    interface: *const PluginInterface,
    priority: i32,
    enabled: bool,
};

pub const PluginInfo = extern struct {
    name: ?[*:0]const u8,
    version: ?[*:0]const u8,
    author: ?[*:0]const u8,
    description: ?[*:0]const u8,
    api_version: u32,
};

pub const PluginInterface = extern struct {
    info: ?*const fn () callconv(.c) PluginInfo,
    init: ?*const fn (*anyopaque) callconv(.c) bool,
    fini: ?*const fn () callconv(.c) void,
    handle_event: ?*const fn (*anyopaque, u32, ?*anyopaque) callconv(.c) void,
    config_update: ?*const fn ([*:0]const u8, [*:0]const u8) callconv(.c) void,
};

pub const PluginManager = struct {
    plugins: std.ArrayListUnmanaged(Plugin) = .{},
    allocator: std.mem.Allocator,
    compositor: *anyopaque,

    pub fn init(allocator: std.mem.Allocator, compositor: *anyopaque) PluginManager {
        return .{
            .allocator = allocator,
            .compositor = compositor,
        };
    }

    pub fn deinit(self: *PluginManager) void {
        self.unloadAll();
        self.plugins.deinit(self.allocator);
    }

    pub fn loadPlugin(self: *PluginManager, path: []const u8, priority: i32) !void {
        const path_c = try self.allocator.dupeZ(u8, path);
        defer self.allocator.free(path_c);

        const handle = c.dlopen(path_c.ptr, c.RTLD_NOW);
        if (handle == null) {
            return error.DlOpenFailed;
        }

        const get_interface_sym = c.dlsym(handle, "wavo_plugin_get_interface");
        if (get_interface_sym == null) {
            _ = c.dlclose(handle);
            return error.SymbolNotFound;
        }

        const get_interface: *const fn () callconv(.c) ?*const PluginInterface = @ptrCast(get_interface_sym);
        const plugin_interface = get_interface() orelse {
            _ = c.dlclose(handle);
            return error.NullInterface;
        };

        const info = if (plugin_interface.info) |info_fn| info_fn() else .{
            .name = null,
            .version = null,
            .author = null,
            .description = null,
            .api_version = 0,
        };

        const name = if (info.name) |n| std.mem.span(n) else "unknown";
        const version = if (info.version) |v| std.mem.span(v) else "0.0.0";

        const name_owned = try self.allocator.dupe(u8, name);
        const version_owned = try self.allocator.dupe(u8, version);

        var plugin = Plugin{
            .name = name_owned,
            .version = version_owned,
            .handle = handle,
            .interface = plugin_interface,
            .priority = priority,
            .enabled = false,
        };

        if (plugin_interface.init) |init_fn| {
            if (!init_fn(self.compositor)) {
                self.allocator.free(name_owned);
                self.allocator.free(version_owned);
                _ = c.dlclose(handle);
                return error.InitFailed;
            }
        }

        plugin.enabled = true;
        try self.plugins.append(self.allocator, plugin);

        std.sort.insertion(Plugin, self.plugins.items, {}, struct {
            fn lessThan(_: void, a: Plugin, b: Plugin) bool {
                return a.priority > b.priority;
            }
        }.lessThan);
    }

    pub fn unloadPlugin(self: *PluginManager, name: []const u8) void {
        for (self.plugins.items, 0..) |plugin, i| {
            if (std.mem.eql(u8, plugin.name, name)) {
                if (plugin.interface.fini) |fini_fn| {
                    fini_fn();
                }
                if (plugin.handle) |handle| {
                    _ = c.dlclose(handle);
                }
                self.allocator.free(plugin.name);
                self.allocator.free(plugin.version);
                _ = self.plugins.swapRemove(i);
                return;
            }
        }
    }

    pub fn unloadAll(self: *PluginManager) void {
        var i: usize = self.plugins.items.len;
        while (i > 0) : (i -= 1) {
            const plugin = self.plugins.items[i - 1];
            if (plugin.interface.fini) |fini_fn| {
                fini_fn();
            }
            if (plugin.handle) |handle| {
                _ = c.dlclose(handle);
            }
            self.allocator.free(plugin.name);
            self.allocator.free(plugin.version);
        }
        self.plugins.clearRetainingCapacity();
    }

    pub fn getPlugin(self: *PluginManager, name: []const u8) ?*Plugin {
        for (self.plugins.items) |*plugin| {
            if (std.mem.eql(u8, plugin.name, name)) {
                return plugin;
            }
        }
        return null;
    }

    pub fn getPlugins(self: *PluginManager) []Plugin {
        return self.plugins.items;
    }

    pub fn handleEvent(self: *PluginManager, event_type: u32, data: ?*anyopaque) void {
        for (self.plugins.items) |plugin| {
            if (plugin.enabled and plugin.interface.handle_event != null) {
                plugin.interface.handle_event.?(self.compositor, event_type, data);
            }
        }
    }

    pub fn updateConfig(self: *PluginManager, plugin_name: []const u8, key: []const u8, value: []const u8) void {
        if (self.getPlugin(plugin_name)) |plugin| {
            if (plugin.interface.config_update) |config_fn| {
                const key_z = std.mem.span(key);
                const value_z = std.mem.span(value);
                config_fn(key_z.ptr, value_z.ptr);
            }
        }
    }
};
