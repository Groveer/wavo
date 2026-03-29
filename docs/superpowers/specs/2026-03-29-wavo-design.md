# Wavo - 基于 zig-wlroots 的 Wayland 合成器设计文档

## 1. 项目概述

**Wavo** 是一个基于 zig-wlroots 的高可配置 Wayland 合成器，面向开发者/极客用户。

### 1.1 核心目标

- 高可配置：声明式 TOML 配置文件
- 插件系统：C ABI 动态库插件，支持任意语言编写
- 事件驱动架构：核心通过事件总线与插件通信
- 模块化渲染：支持 OpenGL/Vulkan/Software 后端

### 1.2 技术栈

- **语言**: Zig 0.13+
- **核心库**: zig-wlroots (wlroots 0.18+)
- **渲染**: OpenGL ES 3.0 / Vulkan 1.2 / Software
- **配置**: TOML 格式

---

## 2. 系统架构

### 2.1 架构概览

```
┌─────────────────────────────────────────────────────────────┐
│                      Wavo Core                               │
├──────────────┬──────────────┬──────────────┬────────────────┤
│  Wayland     │   Event      │   Plugin     │    Config      │
│  Protocol    │   Bus        │   Manager    │    Parser      │
├──────────────┴──────────────┴──────────────┴────────────────┤
│                   Rendering Backend                          │
│              (OpenGL / Vulkan / Software)                    │
└─────────────────────────────────────────────────────────────┘
         ▲                    ▲                    ▲
         │                    │                    │
   ┌─────┴─────┐        ┌─────┴─────┐        ┌─────┴─────┐
   │  Layout   │        │  Visual   │        │   Other   │
   │  Plugin   │        │  Plugin   │        │  Plugins  │
   └───────────┘        └───────────┘        └───────────┘
```

### 2.2 核心模块

| 模块 | 职责 | 依赖 |
|------|------|------|
| Compositor | 核心合成器，协调各模块 | 所有模块 |
| EventBus | 事件分发，插件通信 | 无 |
| PluginManager | 加载/卸载插件，管理生命周期 | EventBus |
| ConfigParser | 解析 TOML 配置 | 无 |
| WindowManager | View 创建、销毁、焦点管理 | wlroots |
| OutputManager | 多显示器支持、渲染循环 | wlroots |
| InputHandler | 键盘、鼠标、触控事件 | wlroots |
| RenderBackend | 渲染抽象层 | OpenGL/Vulkan |

---

## 3. 事件系统

### 3.1 事件类型定义

```zig
pub const EventType = enum(u32) {
    // 生命周期事件
    compositor_start = 0x0001,
    compositor_stop = 0x0002,
    
    // 窗口管理事件
    view_create = 0x0100,
    view_destroy = 0x0101,
    view_map = 0x0102,
    view_unmap = 0x0103,
    view_move = 0x0104,
    view_resize = 0x0105,
    view_focus = 0x0106,
    view_request_move = 0x0107,
    view_request_resize = 0x0108,
    
    // 输出事件
    output_add = 0x0200,
    output_remove = 0x0201,
    output_frame = 0x0202,
    output_frame_pre = 0x0203,
    output_frame_post = 0x0204,
    
    // 输入事件
    pointer_motion = 0x0300,
    pointer_button = 0x0301,
    pointer_axis = 0x0302,
    keyboard_key = 0x0303,
    keyboard_modifiers = 0x0304,
    touch_down = 0x0305,
    touch_up = 0x0306,
    touch_motion = 0x0307,
    
    // 插件事件
    plugin_load = 0x0400,
    plugin_unload = 0x0401,
    
    // 自定义事件 (插件可使用 0x8000-0xFFFF)
    custom_start = 0x8000,
};
```

### 3.2 事件数据结构

```zig
pub const Event = struct {
    event_type: EventType,
    timestamp: u64,
    data: EventData,
    
    pub const EventData = union {
        compositor: void,
        view: *View,
        output: *Output,
        pointer_motion: struct {
            x: f64,
            y: f64,
            dx: f64,
            dy: f64,
        },
        pointer_button: struct {
            button: u32,
            state: ButtonState,
        },
        keyboard_key: struct {
            keycode: u32,
            keysym: u32,
            state: KeyState,
            modifiers:Modifiers,
        },
        plugin: struct {
            name: []const u8,
            handle: ?*anyopaque,
        },
        custom: ?*anyopaque,
    };
};
```

### 3.3 事件订阅接口

```zig
pub const EventBus = struct {
    pub fn subscribe(
        self: *EventBus,
        event_type: EventType,
        callback: *const fn (*Event) void,
        priority: i32,
    ) !SubscriptionHandle;
    
    pub fn unsubscribe(self: *EventBus, handle: SubscriptionHandle) void;
    
    pub fn emit(self: *EventBus, event: Event) void;
    
    pub fn emitAsync(self: *EventBus, event: Event) void;
};
```

---

## 4. 插件系统

### 4.1 插件 C ABI 接口

```c
// include/wavo_plugin.h
#ifndef WAVO_PLUGIN_H
#define WAVO_PLUGIN_H

#include <stdint.h>
#include <stdbool.h>

#define WAVO_API_VERSION 1
#define WAVO_EXPORT __attribute__((visibility("default")))

typedef struct wavo_compositor wavo_compositor;
typedef struct wavo_view wavo_view;
typedef struct wavo_output wavo_output;

// 插件元信息
typedef struct {
    const char* name;
    const char* version;
    const char* author;
    const char* description;
    uint32_t api_version;
} wavo_plugin_info;

// 插件接口
typedef struct {
    // 返回插件信息
    wavo_plugin_info (*info)(void);
    
    // 初始化插件，返回是否成功
    bool (*init)(wavo_compositor* comp);
    
    // 清理资源
    void (*fini)(void);
    
    // 处理事件
    void (*handle_event)(wavo_compositor* comp, uint32_t event_type, void* data);
    
    // 可选：配置更新回调
    void (*config_update)(const char* key, const char* value);
} wavo_plugin_interface;

// 插件必须导出的符号
WAVO_EXPORT wavo_plugin_interface* wavo_plugin_get_interface(void);

// ============ 核心提供给插件的 API ============

// 事件订阅
typedef void (*wavo_event_callback)(wavo_compositor* comp, uint32_t event_type, void* data, void* userdata);
uint64_t wavo_subscribe_event(wavo_compositor* comp, uint32_t event_type, wavo_event_callback callback, void* userdata, int32_t priority);
void wavo_unsubscribe_event(wavo_compositor* comp, uint64_t subscription_id);

// 事件发射
void wavo_emit_event(wavo_compositor* comp, uint32_t event_type, void* data);

// 窗口操作
wavo_view** wavo_get_views(wavo_compositor* comp, size_t* count);
void wavo_view_set_geometry(wavo_view* view, int32_t x, int32_t y, int32_t width, int32_t height);
void wavo_view_get_geometry(wavo_view* view, int32_t* x, int32_t* y, int32_t* width, int32_t* height);
void wavo_view_focus(wavo_view* view);
void wavo_view_close(wavo_view* view);
wavo_view* wavo_get_focused_view(wavo_compositor* comp);

// 输出操作
wavo_output** wavo_get_outputs(wavo_compositor* comp, size_t* count);
void wavo_output_get_size(wavo_output* output, int32_t* width, int32_t* height);
wavo_output* wavo_get_focused_output(wavo_compositor* comp);

// 渲染钩子
typedef void (*wavo_render_callback)(wavo_compositor* comp, wavo_output* output, void* userdata);
uint64_t wavo_register_render_hook(wavo_compositor* comp, wavo_output* output, wavo_render_callback pre, wavo_render_callback post, void* userdata);
void wavo_unregister_render_hook(wavo_compositor* comp, uint64_t hook_id);

// 日志
void wavo_log_info(const char* format, ...);
void wavo_log_warn(const char* format, ...);
void wavo_log_error(const char* format, ...);

#endif // WAVO_PLUGIN_H
```

### 4.2 插件生命周期

```
┌──────────────┐
│  扫描插件目录 │
└──────┬───────┘
       │
       ▼
┌──────────────┐
│  dlopen 加载 │
└──────┬───────┘
       │
       ▼
┌────────────────────────────┐
│  wavo_plugin_get_interface │
└──────┬─────────────────────┘
       │
       ▼
┌───────────────────┐
│  检查 API 版本    │
│  (api_version >=) │
└──────┬────────────┘
       │
       ▼
┌──────────────┐
│  调用 init() │◄─── 订阅事件、注册钩子
└──────┬───────┘
       │
       ▼
┌─────────────────────┐
│  运行中             │◄─── handle_event() 处理事件
│  接收事件           │
└──────┬──────────────┘
       │
       ▼
┌──────────────┐
│  调用 fini() │
└──────┬───────┘
       │
       ▼
┌───────────────┐
│  dlclose 卸载 │
└───────────────┘
```

### 4.3 插件优先级

插件加载顺序和事件处理顺序由优先级决定：

- 优先级越高（数值越大），越先加载
- 事件处理顺序：高优先级插件先处理
- 渲染钩子：高优先级 pre 先执行，post 后执行

```
优先级范围:
  1000+ : 核心插件（布局管理器）
  500-999 : 视觉效果插件（blur、动画）
  100-499 : 功能增强插件
  0-99 : 辅助工具插件
```

---

## 5. 配置系统

### 5.1 配置文件格式

```toml
# wavo.toml

[compositor]
name = "wavo"
version = "0.1.0"

[rendering]
# 渲染后端: opengl | vulkan | software
backend = "opengl"
# 帧率限制 (0 = 不限制)
fps_limit = 120
# VSync
vsync = true

[plugins]
# 插件搜索目录
directories = [
    "~/.config/wavo/plugins",
    "~/.local/lib/wavo/plugins",
    "/usr/lib/wavo/plugins",
]

# 加载插件列表
[[plugins.load]]
name = "tiling"
priority = 1000
enabled = true

[[plugins.load]]
name = "blur"
priority = 600
enabled = true
[plugins.load.config]
radius = 10
strength = 0.5

[[plugins.load]]
name = "animations"
priority = 500
enabled = true
[plugins.load.config]
duration = 200
easing = "ease-out-cubic"

# 键绑定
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

# 输出配置
[output.default]
scale = 1.0
transform = "normal"  # normal | 90 | 180 | 270 | flipped
position = { x = 0, y = 0 }

[output."HDMI-A-1"]
scale = 1.5
position = { x = 1920, y = 0 }

# 窗口规则
[[window_rules]]
match = { app_id = "firefox" }
float = false
tag = "browser"

[[window_rules]]
match = { title = "Picture-in-Picture" }
float = true
size = { width = 400, height = 300 }
position = { x = -420, y = 20 }

# 颜色主题 (供插件使用)
[theme]
background = "#1a1b26"
foreground = "#c0caf5"
accent = "#7aa2f7"
```

### 5.2 配置热重载

核心监听配置文件变更，自动重新加载：

1. 修改配置文件
2. 核心检测到变更 (inotify)
3. 解析新配置
4. 发送 `config_reload` 事件给插件
5. 插件更新各自配置

---

## 6. 内置功能模块

### 6.1 Wayland 协议支持

| 协议 | 用途 |
|------|------|
| xdg-shell | 标准应用程序窗口 |
| xdg-output | 输出信息 |
| layer-shell | 面板、通知等 |
| session-lock | 锁屏 |
| relative-pointer | 相对指针移动 |
| pointer-constraints | 指针约束 |
| presentation-time | 展示时间同步 |
| viewporter | 视口变换 |

### 6.2 窗口管理核心

```zig
pub const View = struct {
    // 基础属性
    id: u64,
    surface: *wlr.XdgSurface,
    output: *Output,
    
    // 几何信息
    geometry: Geometry,
    pending_geometry: Geometry,
    
    // 状态
    mapped: bool,
    focused: bool,
    fullscreen: bool,
    floating: bool,
    
    // 标签/工作区
    tags: u32,
    workspace: u8,
    
    // 插件数据存储
    plugin_data: std.AutoHashMap(u32, *anyopaque),
    
    pub const Geometry = struct {
        x: i32,
        y: i32,
        width: i32,
        height: i32,
    };
};

pub const Output = struct {
    id: u64,
    wlr_output: *wlr.Output,
    
    // 几何信息
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    scale: f64,
    transform: wlr.OutputTransform,
    
    // 渲染
    renderer: *Renderer,
    frame_callback: ?*const fn (*Output) void,
    
    // 工作区
    active_workspace: u8,
    workspaces: [10]Workspace,
    
    pub const Workspace = struct {
        tags: u32,
        views: std.ArrayList(*View),
    };
};
```

### 6.3 渲染后端

```zig
pub const RenderBackend = enum {
    opengl,
    vulkan,
    software,
};

pub const Renderer = struct {
    backend: RenderBackend,
    
    // 渲染接口
    pub fn beginFrame(self: *Renderer, output: *Output) !void;
    pub fn endFrame(self: *Renderer, output: *Output) !void;
    
    pub fn clear(self: *Renderer, color: [4]f32) void;
    pub fn drawTexture(self: *Renderer, texture: *Texture, bounds: Geometry) void;
    pub fn drawRect(self: *Renderer, bounds: Geometry, color: [4]f32) void;
    
    // 着色器效果 (供插件使用)
    pub fn applyShader(self: *Renderer, shader: *Shader, params: ShaderParams) void;
};

pub const ShaderParams = struct {
    blur_radius: f32 = 0,
    blur_strength: f32 = 0,
    opacity: f32 = 1.0,
    saturation: f32 = 1.0,
    // ... 其他着色器参数
};
```

---

## 7. 示例插件

### 7.1 平铺布局插件

```zig
const std = @import("std");
const wavo = @cImport(@cInclude("wavo_plugin.h"));

const TilingLayout = struct {
    gaps: i32 = 4,
    split_ratio: f32 = 0.5,
    layout: Layout = .horizontal,
    
    const Layout = enum {
        horizontal,
        vertical,
    };
};

var layout: TilingLayout = .{};
var compositor: *wavo.wavo_compositor = undefined;

export fn wavo_plugin_get_interface() *const wavo.wavo_plugin_interface {
    return &@import("plugin.zig").interface;
}

pub const interface = wavo.wavo_plugin_interface{
    .info = pluginInfo,
    .init = init,
    .fini = fini,
    .handle_event = handleEvent,
    .config_update = configUpdate,
};

fn pluginInfo() wavo.wavo_plugin_info {
    return .{
        .name = "tiling",
        .version = "0.1.0",
        .author = "wavo",
        .description = "Tiling window layout",
        .api_version = wavo.WAVO_API_VERSION,
    };
}

fn init(comp: *wavo.wavo_compositor) bool {
    compositor = comp;
    
    // 订阅窗口事件
    _ = wavo.wavo_subscribe_event(comp, @intFromEnum(EventType.view_map), onViewMap, null, 1000);
    _ = wavo.wavo_subscribe_event(comp, @intFromEnum(EventType.view_unmap), onViewUnmap, null, 1000);
    _ = wavo.wavo_subscribe_event(comp, @intFromEnum(EventType.output_frame_pre), onOutputFrame, null, 1000);
    
    return true;
}

fn fini() void {
    // 清理资源
}

fn handleEvent(comp: *wavo.wavo_compositor, event_type: u32, data: ?*anyopaque) callconv(.C) void {
    _ = comp;
    _ = data;
    
    switch (@as(EventType, @enumFromInt(event_type))) {
        .view_map, .view_unmap => arrangeViews(),
        else => {},
    }
}

fn configUpdate(key: [*:0]const u8, value: [*:0]const u8) callconv(.C) void {
    const key_str = std.mem.span(key);
    const value_str = std.mem.span(value);
    
    if (std.mem.eql(u8, key_str, "gaps")) {
        layout.gaps = std.fmt.parseInt(i32, value_str, 10) catch 4;
    } else if (std.mem.eql(u8, key_str, "split_ratio")) {
        layout.split_ratio = std.fmt.parseFloat(f32, value_str) catch 0.5;
    }
}

fn arrangeViews() void {
    var count: usize = 0;
    const views = wavo.wavo_get_views(compositor, &count);
    defer std.c.free(views);
    
    if (count == 0) return;
    
    var out_count: usize = 0;
    const outputs = wavo.wavo_get_outputs(compositor, &out_count);
    defer std.c.free(outputs);
    
    var width: i32 = undefined;
    var height: i32 = undefined;
    wavo.wavo_output_get_size(outputs[0], &width, &height);
    
    const view_width = @divTrunc(width - layout.gaps * @as(i32, @intCast(count + 1)), @as(i32, @intCast(count)));
    
    for (0..count) |i| {
        const x = layout.gaps + @as(i32, @intCast(i)) * (view_width + layout.gaps);
        wavo.wavo_view_set_geometry(
            views[i],
            x,
            layout.gaps,
            view_width,
            height - 2 * layout.gaps,
        );
    }
}

const EventType = enum(u32) {
    view_map = 0x0102,
    view_unmap = 0x0103,
    output_frame_pre = 0x0203,
};
```

### 7.2 模糊效果插件

```c
// plugins/blur/plugin.c
#include <wavo_plugin.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    int radius;
    float strength;
} BlurConfig;

static BlurConfig config = { .radius = 10, .strength = 0.5f };
static wavo_compositor* comp_global = NULL;
static uint64_t render_hook_id = 0;

static void pre_render(wavo_compositor* comp, wavo_output* output, void* userdata) {
    (void)userdata;
    // 应用模糊着色器
    // 这里需要渲染后端支持
}

static void post_render(wavo_compositor* comp, wavo_output* output, void* userdata) {
    (void)comp;
    (void)output;
    (void)userdata;
}

static wavo_plugin_info plugin_info(void) {
    return (wavo_plugin_info){
        .name = "blur",
        .version = "0.1.0",
        .author = "wavo",
        .description = "Blur effect for windows",
        .api_version = WAVO_API_VERSION,
    };
}

static bool plugin_init(wavo_compositor* comp) {
    comp_global = comp;
    
    // 注册渲染钩子
    size_t output_count;
    wavo_output** outputs = wavo_get_outputs(comp, &output_count);
    
    for (size_t i = 0; i < output_count; i++) {
        render_hook_id = wavo_register_render_hook(
            comp, outputs[i],
            pre_render, post_render,
            NULL
        );
    }
    
    free(outputs);
    return true;
}

static void plugin_fini(void) {
    if (render_hook_id) {
        wavo_unregister_render_hook(comp_global, render_hook_id);
    }
}

static void config_update(const char* key, const char* value) {
    if (strcmp(key, "radius") == 0) {
        config.radius = atoi(value);
    } else if (strcmp(key, "strength") == 0) {
        config.strength = atof(value);
    }
}

WAVO_EXPORT wavo_plugin_interface* wavo_plugin_get_interface(void) {
    static wavo_plugin_interface iface = {
        .info = plugin_info,
        .init = plugin_init,
        .fini = plugin_fini,
        .handle_event = NULL,
        .config_update = config_update,
    };
    return &iface;
}
```

---

## 8. 目录结构

```
wavo/
├── src/
│   ├── main.zig              # 入口点
│   ├── compositor.zig        # 核心合成器
│   ├── event_bus.zig         # 事件总线
│   ├── plugin_manager.zig    # 插件管理器
│   ├── config.zig            # 配置解析
│   ├── window_manager.zig    # 窗口管理
│   ├── output_manager.zig    # 输出管理
│   ├── input_handler.zig     # 输入处理
│   ├── render/
│   │   ├── renderer.zig      # 渲染器抽象
│   │   ├── opengl.zig        # OpenGL 后端
│   │   ├── vulkan.zig        # Vulkan 后端
│   │   └── software.zig      # 软件渲染
│   └── protocols/
│       ├── xdg_shell.zig
│       ├── layer_shell.zig
│       └── session_lock.zig
├── include/
│   └── wavo_plugin.h         # 插件 API 头文件
├── plugins/
│   ├── tiling/               # 平铺布局插件
│   ├── stacking/             # 堆叠布局插件
│   ├── blur/                 # 模糊效果插件
│   └── animations/           # 窗口动画插件
├── config/
│   └── default.toml          # 默认配置
├── docs/
│   └── superpowers/
│       └── specs/
│           └── 2026-03-29-wavo-design.md
├── build.zig
└── build.zig.zon
```

---

## 9. 依赖关系

### 9.1 构建依赖

```zig
// build.zig.zon
.{
    .name = "wavo",
    .version = "0.1.0",
    .dependencies = .{
        .wlroots = .{
            .url = "https://github.com/swaywm/zig-wlroots/archive/refs/heads/master.tar.gz",
            .hash = "...",
        },
        .zig_args = .{
            .url = "https://github.com/MasterQ32/zig-args/archive/refs/heads/main.tar.gz",
            .hash = "...",
        },
    },
};
```

### 9.2 运行时依赖

- wlroots 0.18+
- wayland-server
- OpenGL ES 3.0 / Vulkan 1.2
- libinput
- libdrm

---

## 10. 开发阶段规划

### Phase 1: 核心框架 (预计 2 周)
- 基础 compositor 框架
- 事件总线实现
- 基础渲染循环
- xdg-shell 协议支持

### Phase 2: 插件系统 (预计 1 周)
- 插件加载/卸载机制
- C ABI 接口实现
- 事件订阅 API
- 渲染钩子 API

### Phase 3: 配置系统 (预计 1 周)
- TOML 解析
- 配置热重载
- 键绑定系统
- 窗口规则

### Phase 4: 示例插件 (预计 2 周)
- 平铺布局插件
- 堆叠布局插件
- 模糊效果插件
- 窗口动画插件

### Phase 5: 完善与优化 (持续)
- 更多协议支持
- 性能优化
- 文档完善
- 测试覆盖
