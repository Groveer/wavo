const std = @import("std");

pub const CompositorConfig = struct {
    name: []const u8 = "wavo",
    version: []const u8 = "0.1.0",
};

pub const RenderingConfig = struct {
    backend: []const u8 = "opengl",
    fps_limit: u32 = 120,
    vsync: bool = true,
};

pub const PluginLoadConfig = struct {
    name: []const u8 = "",
    priority: i32 = 100,
    enabled: bool = true,
};

pub const PluginsConfig = struct {
    auto_load: bool = true,
    directories: []const []const u8 = &.{ "/usr/local/lib/wavo/plugins", "./plugins" },
    load: []const PluginLoadConfig = &.{},
};

pub const LayoutConfig = struct {
    default_layout: []const u8 = "tiling",
    tiling: TilingConfig = .{},
    stacking: StackingConfig = .{},
};

pub const TilingConfig = struct {
    gaps: u32 = 10,
    border_width: u32 = 2,
    focus_follows_mouse: bool = true,
    master_ratio: f64 = 0.6,
};

pub const StackingConfig = struct {
    floating: bool = true,
    fullscreen: bool = true,
};

pub const VisualConfig = struct {
    blur_enabled: bool = false,
    blur_radius: u32 = 10,
    animations_enabled: bool = true,
    animation_duration_ms: u32 = 200,
};

pub const ThemeConfig = struct {
    background: []const u8 = "#1a1b26",
    foreground: []const u8 = "#c0caf5",
    accent: []const u8 = "#7aa2f7",
    border_focused: []const u8 = "#7aa2f7",
    border_unfocused: []const u8 = "#565f89",
};

pub const OutputConfig = struct {
    scale: f64 = 1.0,
    transform: []const u8 = "normal",
};

pub const Config = struct {
    compositor: CompositorConfig = .{},
    rendering: RenderingConfig = .{},
    plugins: PluginsConfig = .{},
    layout: LayoutConfig = .{},
    visual: VisualConfig = .{},
    theme: ThemeConfig = .{},
    keybindings: std.StringHashMapUnmanaged([]const u8) = .{},
    outputs: std.StringHashMapUnmanaged(OutputConfig) = .{},
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) Config {
        return .{
            .allocator = allocator,
        };
    }

    pub fn load(allocator: std.mem.Allocator, path: []const u8) !Config {
        // 简化版：使用默认配置
        _ = path;
        var config: Config = .{ .allocator = allocator };
        // 添加默认 keybindings
        try config.keybindings.put(allocator, "Super+Return", "exec kitty");
        try config.keybindings.put(allocator, "Super+q", "close");
        try config.keybindings.put(allocator, "Super+d", "exec dmenu_run");
        try config.keybindings.put(allocator, "Super+Shift+q", "quit");
        try config.keybindings.put(allocator, "Super+j", "focus next");
        try config.keybindings.put(allocator, "Super+k", "focus previous");
        try config.keybindings.put(allocator, "Super+h", "resize shrink");
        try config.keybindings.put(allocator, "Super+l", "resize grow");
        try config.keybindings.put(allocator, "Super+space", "layout toggle");
        return config;
    }

    pub fn deinit(self: *Config, allocator: std.mem.Allocator) void {
        // 清理 keybindings
        var iter = self.keybindings.iterator();
        while (iter.next()) |entry| {
            allocator.free(entry.key_ptr.*);
            allocator.free(entry.value_ptr.*);
        }
        self.keybindings.deinit(allocator);
        self.outputs.deinit(allocator);
    }
};

pub const ConfigParser = struct {
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) ConfigParser {
        return .{ .allocator = allocator };
    }

    pub fn parseFile(self: *ConfigParser, path: []const u8) !Config {
        const file = try std.fs.cwd().openFile(path, .{});
        defer file.close();

        const contents = try file.readToEndAlloc(self.allocator, std.math.maxInt(usize));
        defer self.allocator.free(contents);

        return self.parse(contents);
    }

    pub fn parse(self: *ConfigParser, contents: []const u8) !Config {
        var config = Config.init(self.allocator);
        errdefer config.deinit();

        var lines = std.mem.splitScalar(u8, contents, '\n');
        var current_section: ?[]const u8 = null;
        var current_subsection: ?[]const u8 = null;

        while (lines.next()) |line| {
            const trimmed = std.mem.trim(u8, line, " \t\r");
            if (trimmed.len == 0 or trimmed[0] == '#') continue;

            if (trimmed[0] == '[') {
                const end = std.mem.indexOf(u8, trimmed, "]") orelse return error.InvalidSyntax;
                const section_full = trimmed[1..end];

                if (std.mem.indexOf(u8, section_full, ".")) |dot| {
                    current_section = section_full[0..dot];
                    current_subsection = section_full[dot + 1 ..];
                } else {
                    current_section = section_full;
                    current_subsection = null;
                }
                continue;
            }

            const eq_pos = std.mem.indexOf(u8, trimmed, "=") orelse continue;
            const key = std.mem.trim(u8, trimmed[0..eq_pos], " \t\"");
            const value = std.mem.trim(u8, trimmed[eq_pos + 1 ..], " \t\"");

            try self.parseKeyValue(&config, current_section, current_subsection, key, value);
        }

        return config;
    }

    fn parseKeyValue(
        self: *ConfigParser,
        config: *Config,
        section: ?[]const u8,
        subsection: ?[]const u8,
        key: []const u8,
        value: []const u8,
    ) !void {
        _ = self;

        if (section) |s| {
            if (std.mem.eql(u8, s, "compositor")) {
                if (std.mem.eql(u8, key, "name")) {
                    config.compositor.name = try config.allocator.dupe(u8, value);
                } else if (std.mem.eql(u8, key, "version")) {
                    config.compositor.version = try config.allocator.dupe(u8, value);
                }
            } else if (std.mem.eql(u8, s, "rendering")) {
                if (std.mem.eql(u8, key, "backend")) {
                    config.rendering.backend = try config.allocator.dupe(u8, value);
                } else if (std.mem.eql(u8, key, "fps_limit")) {
                    config.rendering.fps_limit = std.fmt.parseInt(u32, value, 10) catch 120;
                } else if (std.mem.eql(u8, key, "vsync")) {
                    config.rendering.vsync = std.mem.eql(u8, value, "true");
                }
            } else if (std.mem.eql(u8, s, "keybindings")) {
                const key_copy = try config.allocator.dupe(u8, key);
                const value_copy = try config.allocator.dupe(u8, value);
                try config.keybindings.put(config.allocator, key_copy, value_copy);
            } else if (std.mem.eql(u8, s, "output")) {
                if (subsection) |sub| {
                    var output_cfg = OutputConfig{};
                    if (std.mem.eql(u8, key, "scale")) {
                        output_cfg.scale = std.fmt.parseFloat(f64, value) catch 1.0;
                    } else if (std.mem.eql(u8, key, "transform")) {
                        output_cfg.transform = try config.allocator.dupe(u8, value);
                    }
                    const sub_copy = try config.allocator.dupe(u8, sub);
                    try config.output.put(config.allocator, sub_copy, output_cfg);
                }
            } else if (std.mem.eql(u8, s, "theme")) {
                if (std.mem.eql(u8, key, "background")) {
                    config.theme.background = try config.allocator.dupe(u8, value);
                } else if (std.mem.eql(u8, key, "foreground")) {
                    config.theme.foreground = try config.allocator.dupe(u8, value);
                } else if (std.mem.eql(u8, key, "accent")) {
                    config.theme.accent = try config.allocator.dupe(u8, value);
                }
            }
        }
    }
};

// 在文件末尾添加

pub const ConfigWatcher = struct {
    config_path: []const u8,
    inotify_fd: i32,
    watch_fd: i32,
    allocator: std.mem.Allocator,
    on_reload: ?*const fn (*Config) void,

    pub fn init(allocator: std.mem.Allocator, config_path: []const u8) !ConfigWatcher {
        const inotify_fd = std.posix.system.inotify_init1(std.posix.system.IN.NONBLOCK);
        if (inotify_fd < 0) return error.InotifyInitFailed;

        const path_z = try allocator.dupeZ(u8, config_path);
        defer allocator.free(path_z);

        const watch_fd = std.posix.system.inotify_add_watch(
            inotify_fd,
            path_z.ptr,
            std.posix.system.IN.MODIFY | std.posix.system.IN.CLOSE_WRITE,
        );
        if (watch_fd < 0) {
            std.posix.close(inotify_fd);
            return error.InotifyWatchFailed;
        }

        return .{
            .config_path = try allocator.dupe(u8, config_path),
            .inotify_fd = inotify_fd,
            .watch_fd = watch_fd,
            .allocator = allocator,
            .on_reload = null,
        };
    }

    pub fn deinit(self: *ConfigWatcher) void {
        _ = std.posix.system.inotify_rm_watch(self.inotify_fd, self.watch_fd);
        std.posix.close(self.inotify_fd);
        self.allocator.free(self.config_path);
    }

    pub fn checkForChanges(self: *ConfigWatcher) !?Config {
        var buf: [4096]u8 = undefined;
        const n = std.posix.read(self.inotify_fd, &buf) catch 0;
        if (n > 0) {
            var parser = ConfigParser.init(self.allocator);
            return parser.parseFile(self.config_path) catch null;
        }
        return null;
    }

    pub fn setReloadCallback(self: *ConfigWatcher, callback: *const fn (*Config) void) void {
        self.on_reload = callback;
    }

    pub fn getPollFd(self: *ConfigWatcher) std.posix.pollfd {
        return .{
            .fd = self.inotify_fd,
            .events = std.posix.POLL.IN,
            .revents = 0,
        };
    }
};
