# Wavo Compositor 整合设计文档

## 概述

本文档描述将 tinywl (zig-wlroots 示例) 与 wavo 原有设计框架整合的架构设计。

### 目标

- 创建一个功能完整的 Wayland compositor
- 支持深度插件集成（布局控制、视觉效果）
- 使用 TOML 声明式配置
- 保持代码可维护性和可扩展性

### 技术栈

- Zig 0.15.2
- zig-wlroots 0.20
- wlroots 0.20
- zig-wayland, zig-xkbcommon, zig-pixman

---

## 架构概览

### 分层架构

```
┌─────────────────────────────────────────────────────────────┐
│                    Plugin Layer                              │
│  ┌─────────┐ ┌─────────┐ ┌─────────┐ ┌─────────┐           │
│  │ Tiling  │ │Stacking │ │  Blur   │ │ Anim's  │           │
│  └────┬────┘ └────┬────┘ └────┬────┘ └────┬────┘           │
│       └───────────┼───────────┼───────────┘                 │
│                   ▼           ▼                              │
│              Plugin API (C ABI)                              │
├─────────────────────────────────────────────────────────────┤
│                    Core Layer                                │
│  ┌───────────────────────────────────────────────────────┐  │
│  │                      Server                            │  │
│  │  ┌────────────┐ ┌────────────┐ ┌────────────────────┐ │  │
│  │  │  Wayland   │ │   Scene    │ │    Input Handler   │ │  │
│  │  │  Protocol  │ │   Graph    │ │ (Seat/Cursor/Kbd)  │ │  │
│  │  └────────────┘ └────────────┘ └────────────────────┘ │  │
│  └───────────────────────────────────────────────────────┘  │
│                                                              │
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────────────┐  │
│  │  EventBus   │  │ WindowManager│ │      Config        │  │
│  │             │  │   (Views)    │ │    (TOML Parser)   │  │
│  └─────────────┘  └─────────────┘  └─────────────────────┘  │
│                                                              │
│  ┌───────────────────────────────────────────────────────┐  │
│  │              Plugin Manager                            │  │
│  │   - 加载/卸载插件                                       │  │
│  │   - 事件分发                                           │  │
│  │   - 布局回调                                           │  │
│  └───────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────┘
                            │
                            ▼
              ┌─────────────────────────┐
              │      wlroots 0.20       │
              │  - Backend (DRM/KMS)    │
              │  - Renderer (OpenGL/Vk) │
              │  - Protocols (xdg-shell)│
              └─────────────────────────┘
```

---

## 核心组件设计

### Server 结构

```zig
// src/server.zig
pub const Server = struct {
    // === Wayland 核心 ===
    wl_server: *wl.Server,
    backend: *wlr.Backend,
    renderer: *wlr.Renderer,
    allocator: *wlr.Allocator,
    scene: *wlr.Scene,

    // === 输出管理 ===
    output_layout: *wlr.OutputLayout,
    scene_output_layout: *wlr.SceneOutputLayout,
    outputs: wl.list.Head(Output, .link),

    // === 窗口管理 ===
    xdg_shell: *wlr.XdgShell,
    layer_shell: ?*wlr.LayerShellV1,  // 可选，用于面板
    views: wl.list.Head(View, .link),
    focused_view: ?*View,

    // === 输入管理 ===
    seat: *wlr.Seat,
    cursor: *wlr.Cursor,
    cursor_mgr: *wlr.XcursorManager,
    keyboards: wl.list.Head(Keyboard, .link),

    // === wavo 子系统 ===
    event_bus: event_bus.EventBus,
    plugin_manager: plugin_manager.PluginManager,
    config: config.Config,
    keybindings: keybindings.Keybindings,

    // === 状态 ===
    cursor_mode: CursorMode,
    grabbed_view: ?*View,
    grab_x: f64,
    grab_y: f64,
    grab_box: wlr.Box,
    resize_edges: wlr.Edges,

    // === 方法 ===
    pub fn init(allocator: std.mem.Allocator) !Server;
    pub fn deinit(self: *Server) void;
    pub fn run(self: *Server) void;
};
```

### View 结构

```zig
// src/view.zig
pub const View = struct {
    server: *Server,
    link: wl.list.Link,
    xdg_toplevel: *wlr.XdgToplevel,
    scene_tree: *wlr.SceneTree,

    // 状态
    x: i32,
    y: i32,
    width: u32,
    height: u32,
    is_floating: bool,
    is_fullscreen: bool,

    // 监听器
    map: wl.Listener(void),
    unmap: wl.Listener(void),
    destroy: wl.Listener(void),
    commit: wl.Listener(*wlr.Surface),
    request_move: wl.Listener(*wlr.XdgToplevel.event.Move),
    request_resize: wl.Listener(*wlr.XdgToplevel.event.Resize),

    pub fn init(view: *View, server: *Server, xdg_toplevel: *wlr.XdgToplevel) !void;
    pub fn deinit(view: *View) void;
    pub fn close(view: *View) void;
    pub fn focus(view: *View) void;
    pub fn setGeometry(view: *View, x: i32, y: i32, width: u32, height: u32) void;
};
```

---

## 事件系统设计

### 事件类型

```zig
// src/event_bus.zig
pub const EventType = enum(u32) {
    // === 生命周期 ===
    compositor_start,
    compositor_stop,

    // === 输出 ===
    output_add,        // data: *Output
    output_remove,
    output_layout_change,

    // === 窗口 ===
    view_add,          // data: ViewEvent
    view_remove,
    view_focus,
    view_unfocus,
    view_map,          // data: ViewEvent
    view_unmap,
    view_move,
    view_resize,

    // === 输入 ===
    key_press,         // data: KeyEvent
    key_release,
    button_press,      // data: ButtonEvent
    button_release,
    pointer_motion,

    // === 渲染 ===
    pre_render,        // data: RenderContext
    post_render,

    // === 配置 ===
    config_reload,
    keybind_trigger,   // data: KeybindEvent
};
```

### 事件数据结构

```zig
pub const KeyEvent = struct {
    keycode: u32,
    keysym: u32,
    modifiers: Modifiers,
    handled: bool = false,
};

pub const ViewEvent = struct {
    view: *View,
    old_geometry: ?Geometry,
    new_geometry: ?Geometry,
};

pub const ButtonEvent = struct {
    button: u32,
    state: ButtonState,
    x: f64,
    y: f64,
};

pub const RenderContext = struct {
    output: *Output,
    damage: ?*wlr.Region,
};

pub const KeybindEvent = struct {
    command: []const u8,
    view: ?*View,
};
```

---

## 插件 API 设计

### C ABI 头文件

```c
// include/wavo_plugin.h
#pragma once
#include <stdint.h>
#include <stdbool.h>

#define WAVO_API_VERSION 2

// === 几何类型 ===
typedef struct {
    int32_t x, y;
    int32_t width, height;
} wavo_geometry;

typedef struct {
    int32_t x, y;
} wavo_position;

typedef struct {
    uint32_t width, height;
} wavo_size;

// === 窗口操作 ===
typedef struct wavo_view wavo_view;

bool wavo_view_get_geometry(wavo_view* view, wavo_geometry* out);
bool wavo_view_set_geometry(wavo_view* view, const wavo_geometry* geo);
bool wavo_view_get_title(wavo_view* view, const char** out);
bool wavo_view_get_app_id(wavo_view* view, const char** out);
bool wavo_view_is_focused(wavo_view* view);
bool wavo_view_focus(wavo_view* view);
bool wavo_view_close(wavo_view* view);
bool wavo_view_set_fullscreen(wavo_view* view, bool fullscreen);

// === 输出操作 ===
uint32_t wavo_get_output_count(void);
bool wavo_get_output_geometry(uint32_t index, wavo_geometry* out);
const char* wavo_get_output_name(uint32_t index);

// === 视图迭代 ===
wavo_view* wavo_view_get_first(void);
wavo_view* wavo_view_get_next(wavo_view* current);
wavo_view* wavo_view_get_focused(void);

// === 事件订阅 ===
void wavo_subscribe_event(uint32_t event_type);
void wavo_unsubscribe_event(uint32_t event_type);

// === 渲染钩子 ===
typedef void (*wavo_render_hook_fn)(void* data);
void wavo_register_render_hook(wavo_render_hook_fn pre, wavo_render_hook_fn post);

// === 配置 ===
bool wavo_config_get_string(const char* key, const char** out);
bool wavo_config_get_int(const char* key, int32_t* out);
bool wavo_config_get_bool(const char* key, bool* out);

// === 插件接口 ===
typedef struct {
    const char* name;
    const char* version;
    const char* author;
    const char* description;
    uint32_t api_version;
} wavo_plugin_info;

typedef struct {
    wavo_plugin_info (*info)(void);
    bool (*init)(void);
    void (*fini)(void);
    void (*handle_event)(uint32_t event_type, void* data);
    void (*config_update)(const char* key, const char* value);

    // === 布局插件 ===
    bool (*layout_view)(wavo_view* view, const wavo_geometry* suggested);
    wavo_view* (*focus_next)(wavo_view* current);
    wavo_view* (*focus_prev)(wavo_view* current);
} wavo_plugin_interface;

// === 导出宏 ===
#define WAVO_PLUGIN_EXPORT(interface) \
    __attribute__((visibility("default"))) \
    const wavo_plugin_interface* wavo_plugin_get_interface(void) { \
        return &interface; \
    }
```

---

## 配置系统设计

### TOML 配置结构

```toml
# config/default.toml

[compositor]
name = "wavo"
version = "0.1.0"

[rendering]
backend = "auto"  # auto, opengl, vulkan, software
fps_limit = 120
vsync = true

[plugins]
auto_load = ["tiling", "blur"]
directories = [
    "~/.config/wavo/plugins",
    "/usr/lib/wavo/plugins",
]

[layout]
default_layout = "tiling"

[layout.tiling]
gaps = 5
border_width = 2
focus_follows_mouse = true
master_ratio = 0.55

[layout.stacking]
gaps = 0

[visual]
blur_enabled = true
blur_radius = 10
animations_enabled = true
animation_duration_ms = 200

[theme]
background = "#1a1b26"
foreground = "#c0caf5"
accent = "#7aa2f7"
border_focused = "#7aa2f7"
border_unfocused = "#414868"

[keybindings]
# 窗口管理
"Super+Return" = "exec kitty"
"Super+q" = "close"
"Super+j" = "focus-next"
"Super+k" = "focus-prev"
"Super+h" = "move-left"
"Super+l" = "move-right"
"Super+f" = "fullscreen"
"Super+space" = "toggle-floating"

# 布局控制
"Super+d" = "layout-tiling"
"Super+s" = "layout-stacking"

# 系统控制
"Super+Shift+e" = "exit"
"Super+Shift+r" = "reload-config"

[output.default]
scale = 1.0
transform = "normal"  # normal, 90, 180, 270, flipped
```

### Config 结构

```zig
// src/config.zig
pub const Config = struct {
    compositor: CompositorConfig,
    rendering: RenderingConfig,
    plugins: PluginsConfig,
    layout: LayoutConfig,
    visual: VisualConfig,
    theme: ThemeConfig,
    keybindings: std.StringHashMapUnmanaged([]const u8),
    outputs: std.StringHashMapUnmanaged(OutputConfig),

    pub fn load(allocator: std.mem.Allocator, path: []const u8) !Config;
    pub fn reload(self: *Config, allocator: std.mem.Allocator) !void;
};
```

---

## 文件结构

```
src/
├── main.zig          # 入口点，创建 Server
├── server.zig        # Server 结构和核心逻辑
├── view.zig          # View 管理
├── output.zig        # Output 管理
├── keyboard.zig      # Keyboard 管理
├── cursor.zig        # Cursor 和指针管理
├── seat.zig          # Seat 和输入设备管理
│
├── event_bus.zig     # 事件系统
├── plugin_manager.zig# 插件管理器
├── plugin_api.zig    # 导出的 C API
├── config.zig        # TOML 配置解析
├── keybindings.zig   # Keybinding 处理
├── types.zig         # 基础类型
│
└── render/
    ├── renderer.zig  # 渲染抽象
    └── opengl.zig    # OpenGL 后端

plugins/
├── tiling/plugin.zig    # 平铺布局插件
├── stacking/plugin.zig  # 堆叠布局插件
├── blur/plugin.zig      # 模糊效果插件
└── animations/plugin.zig# 动画效果插件

config/
└── default.toml      # 默认配置

include/
└── wavo_plugin.h     # 插件 C API 头文件
```

---

## 实现阶段

### 阶段 1: 核心重构
- 重构 main.zig 为 server.zig
- 将 Toplevel 重命名为 View
- 添加 EventBus 基础设施

### 阶段 2: 插件系统整合
- 更新 plugin_manager.zig 使用新的事件系统
- 实现导出的 C API 函数
- 更新插件接口

### 阶段 3: 配置系统整合
- 添加 keybindings 处理
- 实现配置热重载
- 连接配置到核心功能

### 阶段 4: 插件更新
- 更新 tiling 插件使用新 API
- 更新 stacking 插件使用新 API
- 更新 blur/animations 插件

### 阶段 5: 测试和文档
- 集成测试
- 用户文档
- 示例配置

---

## 成功标准

1. compositor 可以成功启动并显示窗口
2. 插件可以控制窗口布局
3. keybindings 可以正常工作
4. 配置热重载正常工作
5. 支持多显示器
6. 无内存泄漏
