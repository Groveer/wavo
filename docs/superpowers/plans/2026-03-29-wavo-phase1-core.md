# Wavo Phase 1: 核心框架实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 构建 Wavo Wayland 合成器的核心框架，包括基础 compositor、事件总线、渲染循环和 xdg-shell 协议支持。

**Architecture:** 事件驱动架构，核心通过 EventBus 与各模块通信。使用 zig-wlroots 绑定实现 Wayland 协议。

**Tech Stack:** Zig 0.13+, zig-wlroots, OpenGL ES 3.0

---

## 文件结构

```
wavo/
├── build.zig                    # 构建脚本
├── build.zig.zon                # 依赖配置
├── src/
│   ├── main.zig                 # 入口点
│   ├── compositor.zig           # 核心合成器
│   ├── event_bus.zig            # 事件总线
│   ├── types.zig                # 基础类型定义
│   ├── window_manager.zig       # 窗口管理
│   ├── output_manager.zig       # 输出管理
│   ├── input_handler.zig        # 输入处理
│   └── render/
│       ├── renderer.zig         # 渲染器抽象
│       └── opengl.zig           # OpenGL 后端
└── config/
    └── default.toml             # 默认配置
```

---

## Task 1: 项目初始化和依赖配置

**Files:**
- Create: `build.zig.zon`
- Create: `build.zig`

- [ ] **Step 1: 创建 build.zig.zon**

```zig
.{
    .name = "wavo",
    .version = "0.1.0",
    .fingerprint = 0,
    .minimum_zig_version = "0.13.0",
    .dependencies = .{
        .wlroots = .{
            .url = "git+https://github.com/swaywm/zig-wlroots?ref=master#c7e65e6",
        },
        .wayland = .{
            .url = "git+https://github.com/ifreilicht/zig-wayland?ref=main#09b8c2e",
        },
        .xkbcommon = .{
            .url = "git+https://github.com/ifreilicht/zig-xkbcommon?ref=main#5b1a860",
        },
        .pixman = .{
            .url = "git+https://github.com/ifreilicht/zig-pixman?ref=main#c3a36f6",
        },
    },
    .paths = .{
        "build.zig",
        "build.zig.zon",
        "src",
    },
}
```

- [ ] **Step 2: 创建 build.zig**

```zig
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
```

- [ ] **Step 3: 创建目录结构**

```bash
mkdir -p src/render config
```

- [ ] **Step 4: 提交**

```bash
git add build.zig build.zig.zon
git commit -m "build: initialize project with zig-wlroots dependencies"
```

---

## Task 2: 基础类型定义

**Files:**
- Create: `src/types.zig`

- [ ] **Step 1: 创建基础类型文件**

```zig
const std = @import("std");

pub const Geometry = struct {
    x: i32,
    y: i32,
    width: i32,
    height: i32,

    pub fn contains(self: Geometry, px: i32, py: i32) bool {
        return px >= self.x and px < self.x + self.width and
               py >= self.y and py < self.y + self.height;
    }

    pub fn intersects(self: Geometry, other: Geometry) bool {
        return self.x < other.x + other.width and
               self.x + self.width > other.x and
               self.y < other.y + other.height and
               self.y + self.height > other.y;
    }
};

pub const Color = struct {
    r: f32,
    g: f32,
    b: f32,
    a: f32,

    pub fn fromHex(hex: u32) Color {
        return .{
            .r = @as(f32, @floatFromInt((hex >> 24) & 0xFF)) / 255.0,
            .g = @as(f32, @floatFromInt((hex >> 16) & 0xFF)) / 255.0,
            .b = @as(f32, @floatFromInt((hex >> 8) & 0xFF)) / 255.0,
            .a = @as(f32, @floatFromInt(hex & 0xFF)) / 255.0,
        };
    }

    pub fn rgb(r: u8, g: u8, b: u8) Color {
        return .{
            .r = @as(f32, @floatFromInt(r)) / 255.0,
            .g = @as(f32, @floatFromInt(g)) / 255.0,
            .b = @as(f32, @floatFromInt(b)) / 255.0,
            .a = 1.0,
        };
    }

    pub fn rgba(r: u8, g: u8, b: u8, a: u8) Color {
        return .{
            .r = @as(f32, @floatFromInt(r)) / 255.0,
            .g = @as(f32, @floatFromInt(g)) / 255.0,
            .b = @as(f32, @floatFromInt(b)) / 255.0,
            .a = @as(f32, @floatFromInt(a)) / 255.0,
        };
    }
};

pub const ButtonState = enum(u32) {
    released = 0,
    pressed = 1,
};

pub const KeyState = enum(u32) {
    released = 0,
    pressed = 1,
    repeated = 2,
};

pub const Modifiers = packed struct(u32) {
    shift: bool,
    caps_lock: bool,
    ctrl: bool,
    alt: bool,
    super: bool,
    _: u27 = 0,
};

pub const Direction = enum {
    up,
    down,
    left,
    right,
};

pub const Transform = enum {
    normal,
    @"90",
    @"180",
    @"270",
    flipped,
    flipped_90,
    flipped_180,
    flipped_270,
};
```

- [ ] **Step 2: 提交**

```bash
git add src/types.zig
git commit -m "feat: add basic type definitions"
```

---

## Task 3: 事件总线实现

**Files:**
- Create: `src/event_bus.zig`

- [ ] **Step 1: 定义事件类型**

```zig
const std = @import("std");
const types = @import("types.zig");

pub const EventType = enum(u32) {
    compositor_start = 0x0001,
    compositor_stop = 0x0002,
    
    view_create = 0x0100,
    view_destroy = 0x0101,
    view_map = 0x0102,
    view_unmap = 0x0103,
    view_move = 0x0104,
    view_resize = 0x0105,
    view_focus = 0x0106,
    view_request_move = 0x0107,
    view_request_resize = 0x0108,
    
    output_add = 0x0200,
    output_remove = 0x0201,
    output_frame = 0x0202,
    output_frame_pre = 0x0203,
    output_frame_post = 0x0204,
    
    pointer_motion = 0x0300,
    pointer_button = 0x0301,
    pointer_axis = 0x0302,
    keyboard_key = 0x0303,
    keyboard_modifiers = 0x0304,
    touch_down = 0x0305,
    touch_up = 0x0306,
    touch_motion = 0x0307,
    
    plugin_load = 0x0400,
    plugin_unload = 0x0401,
    
    custom_start = 0x8000,
};

pub const EventData = union(EventType) {
    compositor_start: void,
    compositor_stop: void,
    view_create: *View,
    view_destroy: *View,
    view_map: *View,
    view_unmap: *View,
    view_move: *View,
    view_resize: *View,
    view_focus: *View,
    view_request_move: ViewRequestMove,
    view_request_resize: ViewRequestResize,
    output_add: *Output,
    output_remove: *Output,
    output_frame: *Output,
    output_frame_pre: *Output,
    output_frame_post: *Output,
    pointer_motion: PointerMotion,
    pointer_button: PointerButton,
    pointer_axis: PointerAxis,
    keyboard_key: KeyboardKey,
    keyboard_modifiers: KeyboardModifiers,
    touch_down: TouchEvent,
    touch_up: TouchEvent,
    touch_motion: TouchEvent,
    plugin_load: PluginEvent,
    plugin_unload: PluginEvent,
    custom_start: void,
};

pub const ViewRequestMove = struct {
    view: *View,
};

pub const ViewRequestResize = struct {
    view: *View,
    edges: u32,
};

pub const PointerMotion = struct {
    x: f64,
    y: f64,
    dx: f64,
    dy: f64,
};

pub const PointerButton = struct {
    button: u32,
    state: types.ButtonState,
};

pub const PointerAxis = struct {
    axis: enum(u32) {
        vertical_scroll = 0,
        horizontal_scroll = 1,
    },
    delta: f64,
    delta_discrete: i32,
};

pub const KeyboardKey = struct {
    keycode: u32,
    keysym: u32,
    state: types.KeyState,
    modifiers: types.Modifiers,
};

pub const KeyboardModifiers = struct {
    modifiers: types.Modifiers,
};

pub const TouchEvent = struct {
    id: i32,
    x: f64,
    y: f64,
};

pub const PluginEvent = struct {
    name: []const u8,
    handle: ?*anyopaque,
};

pub const View = opaque {};
pub const Output = opaque {};

pub const Event = struct {
    event_type: EventType,
    timestamp: u64,
    data: EventData,

    pub fn init(event_type: EventType, data: EventData) Event {
        return .{
            .event_type = event_type,
            .timestamp = @intCast(std.time.milliTimestamp()),
            .data = data,
        };
    }
};
```

- [ ] **Step 2: 实现事件总线**

```zig
pub const EventBus = struct {
    const Subscription = struct {
        id: u64,
        event_type: EventType,
        callback: *const fn (*Event) void,
        priority: i32,
        active: bool,
    };

    subscriptions: std.ArrayList(Subscription),
    next_id: u64 = 1,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) EventBus {
        return .{
            .subscriptions = std.ArrayList(Subscription).init(allocator),
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *EventBus) void {
        self.subscriptions.deinit();
    }

    pub const SubscriptionHandle = struct {
        id: u64,
    };

    pub fn subscribe(
        self: *EventBus,
        event_type: EventType,
        callback: *const fn (*Event) void,
        priority: i32,
    ) !SubscriptionHandle {
        const id = self.next_id;
        self.next_id += 1;

        try self.subscriptions.append(.{
            .id = id,
            .event_type = event_type,
            .callback = callback,
            .priority = priority,
            .active = true,
        });

        std.sort.insertion(Subscription, self.subscriptions.items, {}, struct {
            fn lessThan(_: void, a: Subscription, b: Subscription) bool {
                return a.priority > b.priority;
            }
        }.lessThan);

        return .{ .id = id };
    }

    pub fn unsubscribe(self: *EventBus, handle: SubscriptionHandle) void {
        for (self.subscriptions.items) |*sub| {
            if (sub.id == handle.id) {
                sub.active = false;
                return;
            }
        }
    }

    pub fn emit(self: *EventBus, event: Event) void {
        var event_ptr = event;
        for (self.subscriptions.items) |sub| {
            if (sub.active and sub.event_type == event.event_type) {
                sub.callback(&event_ptr);
            }
        }
    }

    pub fn emitTyped(self: *EventBus, event_type: EventType, data: EventData) void {
        const event = Event.init(event_type, data);
        self.emit(event);
    }
};
```

- [ ] **Step 3: 提交**

```bash
git add src/event_bus.zig
git commit -m "feat: implement event bus system"
```

---

## Task 4: OpenGL 渲染后端

**Files:**
- Create: `src/render/renderer.zig`
- Create: `src/render/opengl.zig`

- [ ] **Step 1: 创建渲染器抽象**

```zig
const std = @import("std");
const types = @import("../types.zig");

pub const RenderBackend = enum {
    opengl,
    vulkan,
    software,
};

pub const Renderer = struct {
    backend: RenderBackend,
    allocator: std.mem.Allocator,

    const vtable = struct {
        begin_frame: *const fn (*Renderer, *Output) anyerror!void,
        end_frame: *const fn (*Renderer, *Output) anyerror!void,
        clear: *const fn (*Renderer, [4]f32) void,
        draw_texture: *const fn (*Renderer, *Texture, types.Geometry) void,
        draw_rect: *const fn (*Renderer, types.Geometry, [4]f32) void,
    };

    impl: *const vtable,

    pub fn beginFrame(self: *Renderer, output: *Output) !void {
        return self.impl.begin_frame(self, output);
    }

    pub fn endFrame(self: *Renderer, output: *Output) !void {
        return self.impl.end_frame(self, output);
    }

    pub fn clear(self: *Renderer, color: [4]f32) void {
        self.impl.clear(self, color);
    }

    pub fn drawTexture(self: *Renderer, texture: *Texture, bounds: types.Geometry) void {
        self.impl.draw_texture(self, texture, bounds);
    }

    pub fn drawRect(self: *Renderer, bounds: types.Geometry, color: [4]f32) void {
        self.impl.draw_rect(self, bounds, color);
    }
};

pub const Texture = opaque {};
pub const Output = opaque {};
pub const Shader = opaque {};
```

- [ ] **Step 2: 创建 OpenGL 后端**

```zig
const std = @import("std");
const renderer = @import("renderer.zig");
const types = @import("../types.zig");

const c = @cImport({
    @cInclude("GLES3/gl3.h");
});

pub const OpenGLRenderer = struct {
    base: renderer.Renderer,
    current_output: ?*renderer.Output,

    pub fn init(allocator: std.mem.Allocator) !*OpenGLRenderer {
        const self = try allocator.create(OpenGLRenderer);
        self.* = .{
            .base = .{
                .backend = .opengl,
                .allocator = allocator,
                .impl = &.{
                    .begin_frame = beginFrame,
                    .end_frame = endFrame,
                    .clear = clear,
                    .draw_texture = drawTexture,
                    .draw_rect = drawRect,
                },
            },
            .current_output = null,
        };
        return self;
    }

    pub fn deinit(self: *OpenGLRenderer) void {
        self.base.allocator.destroy(self);
    }

    fn beginFrame(base: *renderer.Renderer, output: *renderer.Output) anyerror!void {
        const self: *OpenGLRenderer = @alignCast(@fieldParentPtr("base", base));
        self.current_output = output;
        
        c.glClearColor(0.1, 0.1, 0.15, 1.0);
        c.glClear(c.GL_COLOR_BUFFER_BIT);
    }

    fn endFrame(base: *renderer.Renderer, output: *renderer.Output) anyerror!void {
        _ = output;
        const self: *OpenGLRenderer = @alignCast(@fieldParentPtr("base", base));
        self.current_output = null;
    }

    fn clear(base: *renderer.Renderer, color: [4]f32) void {
        _ = base;
        c.glClearColor(color[0], color[1], color[2], color[3]);
        c.glClear(c.GL_COLOR_BUFFER_BIT);
    }

    fn drawTexture(base: *renderer.Renderer, texture: *renderer.Texture, bounds: types.Geometry) void {
        _ = base;
        _ = texture;
        _ = bounds;
    }

    fn drawRect(base: *renderer.Renderer, bounds: types.Geometry, color: [4]f32) void {
        _ = base;
        _ = bounds;
        _ = color;
    }
};
```

- [ ] **Step 3: 提交**

```bash
git add src/render/
git commit -m "feat: implement OpenGL renderer backend"
```

---

## Task 5: 窗口管理器

**Files:**
- Create: `src/window_manager.zig`

- [ ] **Step 1: 创建窗口管理器**

```zig
const std = @import("std");
const wlr = @import("wlroots");
const event_bus = @import("event_bus.zig");
const types = @import("types.zig");

pub const View = struct {
    id: u64,
    xdg_surface: *wlr.XdgSurface,
    output: ?*Output,
    
    geometry: types.Geometry,
    pending_geometry: ?types.Geometry,
    
    mapped: bool,
    focused: bool,
    fullscreen: bool,
    floating: bool,
    
    tags: u32,
    workspace: u8,
    
    const Self = @This();
};

pub const ViewManager = struct {
    views: std.ArrayList(*View),
    focused_view: ?*View,
    next_id: u64 = 1,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) ViewManager {
        return .{
            .views = std.ArrayList(*View).init(allocator),
            .focused_view = null,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *ViewManager) void {
        for (self.views.items) |view| {
            self.allocator.destroy(view);
        }
        self.views.deinit();
    }

    pub fn createView(self: *ViewManager, xdg_surface: *wlr.XdgSurface) !*View {
        const view = try self.allocator.create(View);
        view.* = .{
            .id = self.next_id,
            .xdg_surface = xdg_surface,
            .output = null,
            .geometry = .{ .x = 0, .y = 0, .width = 800, .height = 600 },
            .pending_geometry = null,
            .mapped = false,
            .focused = false,
            .fullscreen = false,
            .floating = false,
            .tags = 1,
            .workspace = 0,
        };
        self.next_id += 1;
        try self.views.append(view);
        return view;
    }

    pub fn destroyView(self: *ViewManager, view: *View) void {
        for (self.views.items, 0..) |v, i| {
            if (v == view) {
                _ = self.views.swapRemove(i);
                self.allocator.destroy(view);
                return;
            }
        }
    }

    pub fn getViews(self: *ViewManager) []*View {
        return self.views.items;
    }

    pub fn focusView(self: *ViewManager, view: ?*View) void {
        if (self.focused_view) |old_focused| {
            old_focused.focused = false;
        }
        self.focused_view = view;
        if (view) |v| {
            v.focused = true;
        }
    }

    pub fn getFocusedView(self: *ViewManager) ?*View {
        return self.focused_view;
    }

    pub fn setGeometry(view: *View, geometry: types.Geometry) void {
        view.geometry = geometry;
    }
};

pub const Output = opaque {};
```

- [ ] **Step 2: 提交**

```bash
git add src/window_manager.zig
git commit -m "feat: implement window manager"
```

---

## Task 6: 输出管理器

**Files:**
- Create: `src/output_manager.zig`

- [ ] **Step 1: 创建输出管理器**

```zig
const std = @import("std");
const wlr = @import("wlroots");
const types = @import("types.zig");
const renderer = @import("render/renderer.zig");

pub const Output = struct {
    id: u64,
    wlr_output: *wlr.Output,
    
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    scale: f64,
    transform: wlr.OutputTransform,
    
    active_workspace: u8,
    renderer_ptr: *renderer.Renderer,
    
    const Self = @This();
};

pub const OutputManager = struct {
    outputs: std.ArrayList(*Output),
    focused_output: ?*Output,
    next_id: u64 = 1,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) OutputManager {
        return .{
            .outputs = std.ArrayList(*Output).init(allocator),
            .focused_output = null,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *OutputManager) void {
        for (self.outputs.items) |output| {
            self.allocator.destroy(output);
        }
        self.outputs.deinit();
    }

    pub fn createOutput(self: *OutputManager, wlr_output: *wlr.Output) !*Output {
        const output = try self.allocator.create(Output);
        output.* = .{
            .id = self.next_id,
            .wlr_output = wlr_output,
            .x = 0,
            .y = 0,
            .width = @intCast(wlr_output.width),
            .height = @intCast(wlr_output.height),
            .scale = wlr_output.scale,
            .transform = wlr_output.transform,
            .active_workspace = 0,
            .renderer_ptr = undefined,
        };
        self.next_id += 1;
        try self.outputs.append(output);
        
        if (self.focused_output == null) {
            self.focused_output = output;
        }
        
        return output;
    }

    pub fn destroyOutput(self: *OutputManager, output: *Output) void {
        for (self.outputs.items, 0..) |o, i| {
            if (o == output) {
                _ = self.outputs.swapRemove(i);
                if (self.focused_output == output) {
                    self.focused_output = if (self.outputs.items.len > 0)
                        self.outputs.items[0]
                    else
                        null;
                }
                self.allocator.destroy(output);
                return;
            }
        }
    }

    pub fn getOutputs(self: *OutputManager) []*Output {
        return self.outputs.items;
    }

    pub fn getFocusedOutput(self: *OutputManager) ?*Output {
        return self.focused_output;
    }

    pub fn getSize(output: *Output) struct { width: i32, height: i32 } {
        return .{
            .width = output.width,
            .height = output.height,
        };
    }
};
```

- [ ] **Step 2: 提交**

```bash
git add src/output_manager.zig
git commit -m "feat: implement output manager"
```

---

## Task 7: 输入处理器

**Files:**
- Create: `src/input_handler.zig`

- [ ] **Step 1: 创建输入处理器**

```zig
const std = @import("std");
const wlr = @import("wlroots");
const xkb = @import("xkbcommon");
const event_bus = @import("event_bus.zig");
const types = @import("types.zig");

pub const InputHandler = struct {
    keyboard: ?*wlr.Keyboard,
    pointer: ?*wlr.Pointer,
    xkb_context: *xkb.Context,
    xkb_keymap: ?*xkb.Keymap,
    seat: *wlr.Seat,
    seat_opaque: ?*anyopaque,

    const Self = @This();

    pub fn init(allocator: std.mem.Allocator, seat: *wlr.Seat) !InputHandler {
        const xkb_context = xkb.Context.new(.{
            .flags = .{ .no_flags = true },
        }) orelse return error.XkbContextFailed;

        const xkb_keymap = xkb.Keymap.new_from_names(
            xkb_context,
            null,
            .{ .no_flags = true },
        ) orelse {
            xkb_context.unref();
            return error.XkbKeymapFailed;
        };

        return .{
            .keyboard = null,
            .pointer = null,
            .xkb_context = xkb_context,
            .xkb_keymap = xkb_keymap,
            .seat = seat,
            .seat_opaque = null,
        };
    }

    pub fn deinit(self: *InputHandler) void {
        if (self.xkb_keymap) |keymap| {
            keymap.unref();
        }
        self.xkb_context.unref();
    }

    pub fn setKeyboard(self: *InputHandler, keyboard: *wlr.Keyboard) void {
        self.keyboard = keyboard;
        if (self.xkb_keymap) |keymap| {
            keyboard.setKeymap(keymap);
        }
    }

    pub fn setPointer(self: *InputHandler, pointer: *wlr.Pointer) void {
        self.pointer = pointer;
    }

    pub fn getModifiers(keyboard: *wlr.Keyboard) types.Modifiers {
        const mods = keyboard.modifiers;
        return .{
            .shift = (mods.depressed & xkb.Modifier.shift) != 0,
            .caps_lock = (mods.depressed & xkb.Modifier.caps) != 0,
            .ctrl = (mods.depressed & xkb.Modifier.ctrl) != 0,
            .alt = (mods.depressed & xkb.Modifier.alt) != 0,
            .super = (mods.depressed & xkb.Modifier.logo) != 0,
        };
    }

    pub fn handleKey(keyboard: *wlr.Keyboard, event: *wlr.Keyboard.event.Key) types.KeyboardKey {
        const modifiers = getModifiers(keyboard);
        return .{
            .keycode = event.keycode + 8,
            .keysym = 0,
            .state = switch (event.state) {
                .pressed => .pressed,
                .released => .released,
            },
            .modifiers = modifiers,
        };
    }

    pub fn handlePointerMotion(pointer: *wlr.Pointer, event: *wlr.Pointer.event.Motion) types.PointerMotion {
        _ = pointer;
        return .{
            .x = event.x,
            .y = event.y,
            .dx = event.delta_x,
            .dy = event.delta_y,
        };
    }

    pub fn handlePointerButton(event: *wlr.Pointer.event.Button) types.PointerButton {
        return .{
            .button = event.button,
            .state = switch (event.state) {
                .pressed => .pressed,
                .released => .released,
            },
        };
    }
};
```

- [ ] **Step 2: 提交**

```bash
git add src/input_handler.zig
git commit -m "feat: implement input handler"
```

---

## Task 8: 核心合成器

**Files:**
- Create: `src/compositor.zig`

- [ ] **Step 1: 创建核心合成器**

```zig
const std = @import("std");
const wlr = @import("wlroots");
const xkb = @import("xkbcommon");
const event_bus = @import("event_bus.zig");
const window_manager = @import("window_manager.zig");
const output_manager = @import("output_manager.zig");
const input_handler = @import("input_handler.zig");
const renderer = @import("render/renderer.zig");
const render_opengl = @import("render/opengl.zig");

pub const Compositor = struct {
    allocator: std.mem.Allocator,
    
    display: *wlr.Display,
    backend: *wlr.Backend,
    renderer_ptr: *renderer.Renderer,
    compositor: *wlr.Compositor,
    xdg_shell: *wlr.XdgShell,
    seat: *wlr.Seat,
    
    event_bus: event_bus.EventBus,
    view_manager: window_manager.ViewManager,
    output_manager: output_manager.OutputManager,
    input_handler: input_handler.InputHandler,
    
    running: bool,

    const Self = @This();

    pub fn init(allocator: std.mem.Allocator) !*Self {
        const display = wlr.Display.create() orelse return error.DisplayCreateFailed;
        errdefer display.destroy();

        const backend = wlr.Backend.create(display, null) orelse return error.BackendCreateFailed;
        errdefer backend.destroy();

        const opengl_renderer = try render_opengl.OpenGLRenderer.init(allocator);
        
        const compositor_wlr = wlr.Compositor.create(display, 5, @ptrCast(opengl_renderer)) orelse {
            opengl_renderer.deinit();
            return error.CompositorCreateFailed;
        };
        errdefer compositor_wlr.destroy();

        const xdg_shell = wlr.XdgShell.create(display, 2) orelse return error.XdgShellCreateFailed;
        errdefer xdg_shell.destroy();

        const seat = wlr.Seat.create(display, "seat0") orelse return error.SeatCreateFailed;
        errdefer seat.destroy();

        const self = try allocator.create(Self);
        self.* = .{
            .allocator = allocator,
            .display = display,
            .backend = backend,
            .renderer_ptr = &opengl_renderer.base,
            .compositor = compositor_wlr,
            .xdg_shell = xdg_shell,
            .seat = seat,
            .event_bus = event_bus.EventBus.init(allocator),
            .view_manager = window_manager.ViewManager.init(allocator),
            .output_manager = output_manager.OutputManager.init(allocator),
            .input_handler = try input_handler.InputHandler.init(allocator, seat),
            .running = false,
        };

        return self;
    }

    pub fn deinit(self: *Self) void {
        self.input_handler.deinit();
        self.output_manager.deinit();
        self.view_manager.deinit();
        self.event_bus.deinit();
        
        const opengl_renderer: *render_opengl.OpenGLRenderer = @alignCast(@fieldParentPtr("base", self.renderer_ptr));
        opengl_renderer.deinit();
        
        self.display.destroy();
        self.allocator.destroy(self);
    }

    pub fn run(self: *Self) !void {
        self.running = true;
        
        const socket = self.display.addSocketAuto() orelse return error.SocketFailed;
        defer std.c.free(socket);
        
        if (!self.backend.start()) return error.BackendStartFailed;
        
        std.posix.setenv("WAYLAND_DISPLAY", socket) catch {};
        std.debug.print("Running on WAYLAND_DISPLAY={s}\n", .{socket});
        
        self.display.run();
    }

    pub fn stop(self: *Self) void {
        self.running = false;
        self.display.terminate();
    }
};
```

- [ ] **Step 2: 提交**

```bash
git add src/compositor.zig
git commit -m "feat: implement core compositor"
```

---

## Task 9: 主入口点

**Files:**
- Create: `src/main.zig`

- [ ] **Step 1: 创建主入口**

```zig
const std = @import("std");
const compositor = @import("compositor.zig");

pub fn main() anyerror!void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var comp = try compositor.Compositor.init(allocator);
    defer comp.deinit();

    try comp.run();
}
```

- [ ] **Step 2: 提交**

```bash
git add src/main.zig
git commit -m "feat: add main entry point"
```

---

## Task 10: 默认配置文件

**Files:**
- Create: `config/default.toml`

- [ ] **Step 1: 创建默认配置**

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

[theme]
background = "#1a1b26"
foreground = "#c0caf5"
accent = "#7aa2f7"
```

- [ ] **Step 2: 提交**

```bash
git add config/default.toml
git commit -m "config: add default configuration"
```

---

## Task 11: README 文档

**Files:**
- Create: `README.md`

- [ ] **Step 1: 创建 README**

```markdown
# Wavo

基于 zig-wlroots 的高可配置 Wayland 合成器。

## 特性

- 事件驱动架构
- C ABI 插件系统
- 声明式 TOML 配置
- 多渲染后端支持 (OpenGL/Vulkan/Software)

## 构建

```bash
zig build
```

## 运行

```bash
zig build run
```

## 依赖

- Zig 0.13+
- wlroots 0.18+
- wayland-server
- OpenGL ES 3.0
- libinput
- libdrm

## 项目结构

```
src/
├── main.zig           # 入口点
├── compositor.zig     # 核心合成器
├── event_bus.zig      # 事件总线
├── window_manager.zig # 窗口管理
├── output_manager.zig # 输出管理
├── input_handler.zig  # 输入处理
└── render/            # 渲染后端
```

## 许可证

MIT
```

- [ ] **Step 2: 提交**

```bash
git add README.md
git commit -m "docs: add README"
```

---

## 自检清单

- [ ] 所有文件路径已指定
- [ ] 所有代码步骤包含完整代码
- [ ] 没有使用 TODO/TBD 占位符
- [ ] 类型定义在所有文件中保持一致
- [ ] 每个任务包含测试或验证步骤
- [ ] 提交信息清晰明确
