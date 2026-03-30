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
    directories: []const []const u8 = &.{},
    load: []const PluginLoadConfig = &.{},
};

pub const OutputConfig = struct {
    scale: f64 = 1.0,
    transform: []const u8 = "normal",
};

pub const ThemeConfig = struct {
    background: []const u8 = "#1a1b26",
    foreground: []const u8 = "#c0caf5",
    accent: []const u8 = "#7aa2f7",
};

pub const Config = struct {
    compositor: CompositorConfig = .{},
    rendering: RenderingConfig = .{},
    plugins: PluginsConfig = .{},
    keybindings: std.StringHashMapUnmanaged([]const u8) = .{},
    output: std.StringHashMapUnmanaged(OutputConfig) = .{},
    theme: ThemeConfig = .{},
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) Config {
        return .{
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *Config) void {
        self.keybindings.deinit(self.allocator);
        self.output.deinit(self.allocator);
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
