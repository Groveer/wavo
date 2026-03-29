# Wavo Phase 3: 配置系统实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 实现 TOML 配置解析、配置热重载、键绑定系统和窗口规则。

**Architecture:** 使用 TOML 解析器读取配置文件，通过 inotify 监听文件变更实现热重载，配置更新后通知插件。

**Tech Stack:** Zig, TOML, inotify

---

## 文件结构

```
wavo/
├── src/
│   ├── config.zig              # 配置解析器
│   └── keybindings.zig         # 键绑定系统
└── config/
    └── default.toml            # 默认配置
```

---

## Task 1: TOML 配置解析器

**Files:**
- Create: `src/config.zig`

- [ ] **Step 1: 创建配置结构体**

```zig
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

pub const PluginConfig = struct {
    name: []const u8,
    priority: i32 = 100,
    enabled: bool = true,
    config: ?std.json.Value = null,
};

pub const PluginsConfig = struct {
    directories: []const []const u8 = &.{},
    load: []const PluginConfig = &.{},
};

pub const OutputConfig = struct {
    scale: f64 = 1.0,
    transform: []const u8 = "normal",
    position: struct {
        x: i32 = 0,
        y: i32 = 0,
    } = .{},
};

pub const WindowRuleMatch = struct {
    app_id: ?[]const u8 = null,
    title: ?[]const u8 = null,
};

pub const WindowRule = struct {
    match: WindowRuleMatch,
    float: bool = false,
    tag: ?[]const u8 = null,
    size: ?struct {
        width: i32,
        height: i32,
    } = null,
    position: ?struct {
        x: i32,
        y: i32,
    } = null,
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
    keybindings: std.StringHashMap([]const u8),
    output: std.StringHashMap(OutputConfig),
    window_rules: []const WindowRule = &.{},
    theme: ThemeConfig = .{},
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) Config {
        return .{
            .keybindings = std.StringHashMap([]const u8).init(allocator),
            .output = std.StringHashMap(OutputConfig).init(allocator),
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *Config) void {
        self.keybindings.deinit();
        self.output.deinit();
    }
};
```

- [ ] **Step 2: 实现 TOML 解析**

```zig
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

        var lines = std.mem.splitAny(u8, contents, "\n");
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
                try config.keybindings.put(key_copy, value_copy);
            } else if (std.mem.eql(u8, s, "output")) {
                if (subsection) |sub| {
                    var output_cfg = OutputConfig{};
                    if (std.mem.eql(u8, key, "scale")) {
                        output_cfg.scale = std.fmt.parseFloat(f64, value) catch 1.0;
                    } else if (std.mem.eql(u8, key, "transform")) {
                        output_cfg.transform = try config.allocator.dupe(u8, value);
                    }
                    const sub_copy = try config.allocator.dupe(u8, sub);
                    try config.output.put(sub_copy, output_cfg);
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
```

- [ ] **Step 3: 提交**

```bash
git add src/config.zig
git commit -m "feat: implement TOML config parser"
```

---

## Task 2: 键绑定系统

**Files:**
- Create: `src/keybindings.zig`

- [ ] **Step 1: 创建键绑定系统**

```zig
const std = @import("std");
const wlr = @import("wlroots");
const xkb = @import("xkbcommon");
const types = @import("types.zig");

pub const KeyBinding = struct {
    modifiers: types.Modifiers,
    key: u32,
    command: []const u8,
};

pub const KeyBindingManager = struct {
    bindings: std.ArrayList(KeyBinding),
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) KeyBindingManager {
        return .{
            .bindings = std.ArrayList(KeyBinding).init(allocator),
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *KeyBindingManager) void {
        for (self.bindings.items) |binding| {
            self.allocator.free(binding.command);
        }
        self.bindings.deinit();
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
        try self.bindings.append(.{
            .modifiers = modifiers,
            .key = key,
            .command = command_copy,
        });
    }

    fn parseKey(key_name: []const u8) u32 {
        const xkb_keys = struct {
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

        if (std.mem.eql(u8, key_name, "Return")) return xkb_keys.Return;
        if (std.mem.eql(u8, key_name, "Tab")) return xkb_keys.Tab;
        if (std.mem.eql(u8, key_name, "Escape")) return xkb_keys.Escape;
        if (std.mem.eql(u8, key_name, "Space")) return xkb_keys.Space;
        if (std.mem.eql(u8, key_name, "Left")) return xkb_keys.Left;
        if (std.mem.eql(u8, key_name, "Up")) return xkb_keys.Up;
        if (std.mem.eql(u8, key_name, "Right")) return xkb_keys.Right;
        if (std.mem.eql(u8, key_name, "Down")) return xkb_keys.Down;

        if (key_name.len == 1 and key_name[0] >= 'a' and key_name[0] <= 'z') {
            return @as(u32, key_name[0]) - 'a' + 0x0061;
        }
        if (key_name.len == 1 and key_name[0] >= 'A' and key_name[0] <= 'Z') {
            return @as(u32, key_name[0]) - 'A' + 0x0041;
        }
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
                binding.modifiers.super == modifiers.super) {
                return binding.command;
            }
        }
        return null;
    }
};

pub const CommandHandler = struct {
    pub const CommandFn = fn ([]const u8, ?*anyopaque) void;

    handlers: std.StringHashMap(*const CommandFn),
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) CommandHandler {
        return .{
            .handlers = std.StringHashMap(*const CommandFn).init(allocator),
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *CommandHandler) void {
        self.handlers.deinit();
    }

    pub fn register(self: *CommandHandler, name: []const u8, handler: *const CommandFn) !void {
        const name_copy = try self.allocator.dupe(u8, name);
        try self.handlers.put(name_copy, handler);
    }

    pub fn execute(self: *CommandHandler, command: []const u8, context: ?*anyopaque) void {
        if (std.mem.startsWith(u8, command, "exec ")) {
            const args = command[5..];
            spawnProcess(args) catch {};
            return;
        }

        var iter = std.mem.splitAny(u8, command, " ");
        const cmd_name = iter.next() orelse return;
        const args_str = if (iter.next()) |a| a else "";

        if (self.handlers.get(cmd_name)) |handler| {
            @call(.auto, handler, .{ args_str, context });
        }
    }

    fn spawnProcess(args: []const u8) !void {
        var iter = std.mem.splitAny(u8, args, " ");
        const argv0 = iter.next() orelse return;
        
        const argv = try std.process.argsAlloc(std.heap.c_allocator);
        defer std.process.argsFree(std.heap.c_allocator, argv);
        
        const pid = try std.posix.fork();
        if (pid == 0) {
            _ = std.posix.setsid();
            const path = try std.heap.c_allocator.dupeZ(u8, argv0);
            defer std.heap.c_allocator.free(path);
            _ = std.c.system(path);
            std.posix.exit(0);
        }
    }
};
```

- [ ] **Step 2: 提交**

```bash
git add src/keybindings.zig
git commit -m "feat: implement keybinding system"
```

---

## Task 3: 配置热重载

**Files:**
- Modify: `src/config.zig`

- [ ] **Step 1: 添加 inotify 监听**

```zig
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
```

- [ ] **Step 2: 提交**

```bash
git add src/config.zig
git commit -m "feat: add config hot reload with inotify"
```

---

## Task 4: 更新默认配置

**Files:**
- Modify: `config/default.toml`

- [ ] **Step 1: 扩展默认配置**

```toml
[compositor]
name = "wavo"
version = "0.1.0"

[rendering]
backend = "opengl"
fps_limit = 120
vsync = true

[plugins]
directories = [
    "~/.config/wavo/plugins",
    "~/.local/lib/wavo/plugins",
    "/usr/lib/wavo/plugins",
]

[[plugins.load]]
name = "tiling"
priority = 1000
enabled = true

[keybindings]
"Super+Return" = "exec alacritty"
"Super+d" = "exec rofi -show drun"
"Super+q" = "close-view"
"Super+f" = "toggle-fullscreen"
"Super+Left" = "focus-left"
"Super+Right" = "focus-right"
"Super+Up" = "focus-up"
"Super+Down" = "focus-down"
"Super+Shift+Left" = "move-left"
"Super+Shift+Right" = "move-right"
"Super+h" = "split-horizontal"
"Super+v" = "split-vertical"
"Super+1" = "workspace-1"
"Super+2" = "workspace-2"
"Super+3" = "workspace-3"

[output.default]
scale = 1.0
transform = "normal"

[theme]
background = "#1a1b26"
foreground = "#c0caf5"
accent = "#7aa2f7"
```

- [ ] **Step 2: 提交**

```bash
git add config/default.toml
git commit -m "config: expand default configuration"
```

---

## 自检清单

- [ ] 所有文件路径已指定
- [ ] 所有代码步骤包含完整代码
- [ ] 没有使用 TODO/TBD 占位符
- [ ] 键绑定解析支持常见组合键
- [ ] 热重载使用 inotify 实现
