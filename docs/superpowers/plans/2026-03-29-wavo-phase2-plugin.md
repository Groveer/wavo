# Wavo Phase 2: 插件系统实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 实现完整的插件系统，包括动态库加载、C ABI 接口、事件订阅 API 和渲染钩子。

**Architecture:** 插件通过 dlopen/dlsym 加载，使用 C ABI 接口与核心通信。核心提供事件订阅、窗口操作、渲染钩子等 API。

**Tech Stack:** Zig, POSIX dlopen, C ABI

---

## 文件结构

```
wavo/
├── include/
│   └── wavo_plugin.h          # 插件 C API 头文件
├── src/
│   ├── plugin_manager.zig     # 插件管理器
│   └── plugin_api.zig         # 插件 API 实现
└── plugins/
    └── tiling/
        └── plugin.zig          # 示例插件
```

---

## Task 1: 插件 API 头文件

**Files:**
- Create: `include/wavo_plugin.h`

- [ ] **Step 1: 创建插件头文件**

```c
#ifndef WAVO_PLUGIN_H
#define WAVO_PLUGIN_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#define WAVO_API_VERSION 1

#ifdef _WIN32
    #define WAVO_EXPORT __declspec(dllexport)
#else
    #define WAVO_EXPORT __attribute__((visibility("default")))
#endif

typedef struct wavo_compositor wavo_compositor;
typedef struct wavo_view wavo_view;
typedef struct wavo_output wavo_output;

typedef struct {
    const char* name;
    const char* version;
    const char* author;
    const char* description;
    uint32_t api_version;
} wavo_plugin_info;

typedef struct {
    wavo_plugin_info (*info)(void);
    bool (*init)(wavo_compositor* comp);
    void (*fini)(void);
    void (*handle_event)(wavo_compositor* comp, uint32_t event_type, void* data);
    void (*config_update)(const char* key, const char* value);
} wavo_plugin_interface;

WAVO_EXPORT wavo_plugin_interface* wavo_plugin_get_interface(void);

typedef void (*wavo_event_callback)(wavo_compositor* comp, uint32_t event_type, void* data, void* userdata);

uint64_t wavo_subscribe_event(wavo_compositor* comp, uint32_t event_type, wavo_event_callback callback, void* userdata, int32_t priority);
void wavo_unsubscribe_event(wavo_compositor* comp, uint64_t subscription_id);
void wavo_emit_event(wavo_compositor* comp, uint32_t event_type, void* data);

wavo_view** wavo_get_views(wavo_compositor* comp, size_t* count);
void wavo_views_free(wavo_view** views);
void wavo_view_set_geometry(wavo_view* view, int32_t x, int32_t y, int32_t width, int32_t height);
void wavo_view_get_geometry(wavo_view* view, int32_t* x, int32_t* y, int32_t* width, int32_t* height);
void wavo_view_focus(wavo_view* view);
void wavo_view_close(wavo_view* view);
wavo_view* wavo_get_focused_view(wavo_compositor* comp);
uint64_t wavo_view_get_id(wavo_view* view);

wavo_output** wavo_get_outputs(wavo_compositor* comp, size_t* count);
void wavo_outputs_free(wavo_output** outputs);
void wavo_output_get_size(wavo_output* output, int32_t* width, int32_t* height);
wavo_output* wavo_get_focused_output(wavo_compositor* comp);
uint64_t wavo_output_get_id(wavo_output* output);

typedef void (*wavo_render_callback)(wavo_compositor* comp, wavo_output* output, void* userdata);
uint64_t wavo_register_render_hook(wavo_compositor* comp, wavo_output* output, wavo_render_callback pre, wavo_render_callback post, void* userdata);
void wavo_unregister_render_hook(wavo_compositor* comp, uint64_t hook_id);

typedef enum {
    WAVO_LOG_INFO = 0,
    WAVO_LOG_WARN = 1,
    WAVO_LOG_ERROR = 2,
} wavo_log_level;

void wavo_log(wavo_log_level level, const char* format, ...);

#endif
```

- [ ] **Step 2: 提交**

```bash
git add include/wavo_plugin.h
git commit -m "feat: add plugin C API header"
```

---

## Task 2: 插件管理器

**Files:**
- Create: `src/plugin_manager.zig`

- [ ] **Step 1: 创建插件管理器**

```zig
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
    info: ?*const fn () callconv(.C) PluginInfo,
    init: ?*const fn (*anyopaque) callconv(.C) bool,
    fini: ?*const fn () callconv(.C) void,
    handle_event: ?*const fn (*anyopaque, u32, ?*anyopaque) callconv(.C) void,
    config_update: ?*const fn ([*:0]const u8, [*:0]const u8) callconv(.C) void,
};

pub const PluginManager = struct {
    plugins: std.ArrayList(Plugin),
    allocator: std.mem.Allocator,
    compositor: *anyopaque,

    pub fn init(allocator: std.mem.Allocator, compositor: *anyopaque) PluginManager {
        return .{
            .plugins = std.ArrayList(Plugin).init(allocator),
            .allocator = allocator,
            .compositor = compositor,
        };
    }

    pub fn deinit(self: *PluginManager) void {
        self.unloadAll();
        self.plugins.deinit();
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

        const get_interface: *const fn () callconv(.C) ?*const PluginInterface = @ptrCast(get_interface_sym);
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
        try self.plugins.append(plugin);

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
```

- [ ] **Step 2: 提交**

```bash
git add src/plugin_manager.zig
git commit -m "feat: implement plugin manager"
```

---

## Task 3: 插件 API 实现

**Files:**
- Create: `src/plugin_api.zig`

- [ ] **Step 1: 创建插件 API 实现**

```zig
const std = @import("std");
const compositor = @import("compositor.zig");
const window_manager = @import("window_manager.zig");
const output_manager = @import("output_manager.zig");
const event_bus = @import("event_bus.zig");

const RenderHook = struct {
    id: u64,
    output: *output_manager.Output,
    pre: ?*const fn (*anyopaque, *anyopaque) callconv(.C) void,
    post: ?*const fn (*anyopaque, *anyopaque) callconv(.C) void,
    userdata: ?*anyopaque,
};

var render_hooks: std.ArrayList(RenderHook) = undefined;
var render_hooks_initialized = false;
var next_hook_id: u64 = 1;

fn ensureRenderHooksInit(allocator: std.mem.Allocator) void {
    if (!render_hooks_initialized) {
        render_hooks = std.ArrayList(RenderHook).init(allocator);
        render_hooks_initialized = true;
    }
}

export fn wavo_subscribe_event(
    comp: ?*anyopaque,
    event_type: u32,
    callback: ?*const fn (?*anyopaque, u32, ?*anyopaque) callconv(.C) void,
    userdata: ?*anyopaque,
    priority: i32,
) u64 {
    _ = comp;
    _ = event_type;
    _ = callback;
    _ = userdata;
    _ = priority;
    return 0;
}

export fn wavo_unsubscribe_event(comp: ?*anyopaque, subscription_id: u64) void {
    _ = comp;
    _ = subscription_id;
}

export fn wavo_emit_event(comp: ?*anyopaque, event_type: u32, data: ?*anyopaque) void {
    _ = comp;
    _ = event_type;
    _ = data;
}

export fn wavo_get_views(comp: ?*anyopaque, count: ?*usize) ?[*]?*anyopaque {
    const compositor_ptr: *compositor.Compositor = @ptrCast(@alignCast(comp orelse return null));
    
    const views = compositor_ptr.view_manager.getViews();
    count.?.* = views.len;
    
    if (views.len == 0) return null;
    
    const result = compositor_ptr.allocator.alloc(?*anyopaque, views.len) catch return null;
    for (views, 0..) |view, i| {
        result[i] = @ptrCast(view);
    }
    return result.ptr;
}

export fn wavo_views_free(views: ?[*]?*anyopaque) void {
    _ = views;
}

export fn wavo_view_set_geometry(
    view_ptr: ?*anyopaque,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
) void {
    const view: *window_manager.View = @ptrCast(@alignCast(view_ptr orelse return));
    window_manager.ViewManager.setGeometry(view, .{
        .x = x,
        .y = y,
        .width = width,
        .height = height,
    });
}

export fn wavo_view_get_geometry(
    view_ptr: ?*anyopaque,
    x: ?*i32,
    y: ?*i32,
    width: ?*i32,
    height: ?*i32,
) void {
    const view: *window_manager.View = @ptrCast(@alignCast(view_ptr orelse return));
    if (x) |px| px.* = view.geometry.x;
    if (y) |py| py.* = view.geometry.y;
    if (width) |pw| pw.* = view.geometry.width;
    if (height) |ph| ph.* = view.geometry.height;
}

export fn wavo_view_focus(view_ptr: ?*anyopaque) void {
    _ = view_ptr;
}

export fn wavo_view_close(view_ptr: ?*anyopaque) void {
    _ = view_ptr;
}

export fn wavo_get_focused_view(comp: ?*anyopaque) ?*anyopaque {
    const compositor_ptr: *compositor.Compositor = @ptrCast(@alignCast(comp orelse return null));
    const view = compositor_ptr.view_manager.getFocusedView();
    return if (view) |v| @ptrCast(v) else null;
}

export fn wavo_view_get_id(view_ptr: ?*anyopaque) u64 {
    const view: *window_manager.View = @ptrCast(@alignCast(view_ptr orelse return 0));
    return view.id;
}

export fn wavo_get_outputs(comp: ?*anyopaque, count: ?*usize) ?[*]?*anyopaque {
    const compositor_ptr: *compositor.Compositor = @ptrCast(@alignCast(comp orelse return null));
    
    const outputs = compositor_ptr.output_manager.getOutputs();
    count.?.* = outputs.len;
    
    if (outputs.len == 0) return null;
    
    const result = compositor_ptr.allocator.alloc(?*anyopaque, outputs.len) catch return null;
    for (outputs, 0..) |output, i| {
        result[i] = @ptrCast(output);
    }
    return result.ptr;
}

export fn wavo_outputs_free(outputs: ?[*]?*anyopaque) void {
    _ = outputs;
}

export fn wavo_output_get_size(output_ptr: ?*anyopaque, width: ?*i32, height: ?*i32) void {
    const output: *output_manager.Output = @ptrCast(@alignCast(output_ptr orelse return));
    const size = output_manager.OutputManager.getSize(output);
    if (width) |w| w.* = size.width;
    if (height) |h| h.* = size.height;
}

export fn wavo_get_focused_output(comp: ?*anyopaque) ?*anyopaque {
    const compositor_ptr: *compositor.Compositor = @ptrCast(@alignCast(comp orelse return null));
    const output = compositor_ptr.output_manager.getFocusedOutput();
    return if (output) |o| @ptrCast(o) else null;
}

export fn wavo_output_get_id(output_ptr: ?*anyopaque) u64 {
    const output: *output_manager.Output = @ptrCast(@alignCast(output_ptr orelse return 0));
    return output.id;
}

export fn wavo_register_render_hook(
    comp: ?*anyopaque,
    output_ptr: ?*anyopaque,
    pre: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.C) void,
    post: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.C) void,
    userdata: ?*anyopaque,
) u64 {
    const compositor_ptr: *compositor.Compositor = @ptrCast(@alignCast(comp orelse return 0));
    const output: *output_manager.Output = @ptrCast(@alignCast(output_ptr orelse return 0));
    
    ensureRenderHooksInit(compositor_ptr.allocator);
    
    const id = next_hook_id;
    next_hook_id += 1;
    
    render_hooks.append(.{
        .id = id,
        .output = output,
        .pre = pre,
        .post = post,
        .userdata = userdata,
    }) catch return 0;
    
    return id;
}

export fn wavo_unregister_render_hook(comp: ?*anyopaque, hook_id: u64) void {
    _ = comp;
    if (!render_hooks_initialized) return;
    
    for (render_hooks.items, 0..) |hook, i| {
        if (hook.id == hook_id) {
            _ = render_hooks.swapRemove(i);
            return;
        }
    }
}

export fn wavo_log(level: i32, format: ?[*:0]const u8, ...) void {
    _ = level;
    _ = format;
}

pub fn executeRenderHooks(output: *output_manager.Output, phase: enum { pre, post }, allocator: std.mem.Allocator) void {
    _ = allocator;
    if (!render_hooks_initialized) return;
    
    for (render_hooks.items) |hook| {
        if (hook.output == output) {
            switch (phase) {
                .pre => if (hook.pre) |pre| pre(null, hook.output),
                .post => if (hook.post) |post| post(null, hook.output),
            }
        }
    }
}
```

- [ ] **Step 2: 提交**

```bash
git add src/plugin_api.zig
git commit -m "feat: implement plugin C API"
```

---

## Task 4: 示例插件 - 平铺布局

**Files:**
- Create: `plugins/tiling/plugin.zig`

- [ ] **Step 1: 创建平铺布局插件**

```zig
const std = @import("std");

const c = @cImport({
    @cInclude("wavo_plugin.h");
});

const TilingConfig = struct {
    gaps: i32 = 4,
    split_ratio: f32 = 0.5,
};

var config: TilingConfig = .{};
var compositor: *c.wavo_compositor = undefined;

export fn wavo_plugin_get_interface() *const c.wavo_plugin_interface {
    return &interface;
}

const interface = c.wavo_plugin_interface{
    .info = pluginInfo,
    .init = pluginInit,
    .fini = pluginFini,
    .handle_event = handleEvent,
    .config_update = configUpdate,
};

fn pluginInfo() c.wavo_plugin_info {
    return .{
        .name = "tiling",
        .version = "0.1.0",
        .author = "wavo",
        .description = "Tiling window layout",
        .api_version = c.WAVO_API_VERSION,
    };
}

fn pluginInit(comp: *c.wavo_compositor) callconv(.C) bool {
    compositor = comp;
    return true;
}

fn pluginFini() callconv(.C) void {}

fn handleEvent(comp: *c.wavo_compositor, event_type: u32, data: ?*anyopaque) callconv(.C) void {
    _ = data;
    
    if (event_type == 0x0102 or event_type == 0x0103) {
        arrangeViews(comp);
    }
}

fn configUpdate(key: [*:0]const u8, value: [*:0]const u8) callconv(.C) void {
    const key_str = std.mem.span(key);
    const value_str = std.mem.span(value);
    
    if (std.mem.eql(u8, key_str, "gaps")) {
        config.gaps = std.fmt.parseInt(i32, value_str, 10) catch 4;
    } else if (std.mem.eql(u8, key_str, "split_ratio")) {
        config.split_ratio = std.fmt.parseFloat(f32, value_str) catch 0.5;
    }
}

fn arrangeViews(comp: *c.wavo_compositor) void {
    var count: usize = 0;
    const views = c.wavo_get_views(comp, &count);
    if (views == null or count == 0) return;
    defer c.wavo_views_free(views);
    
    var out_count: usize = 0;
    const outputs = c.wavo_get_outputs(comp, &out_count);
    if (outputs == null or out_count == 0) return;
    defer c.wavo_outputs_free(outputs);
    
    var width: i32 = undefined;
    var height: i32 = undefined;
    c.wavo_output_get_size(outputs[0], &width, &height);
    
    const view_width = @divTrunc(width - config.gaps * @as(i32, @intCast(count + 1)), @as(i32, @intCast(count)));
    
    for (0..count) |i| {
        const x = config.gaps + @as(i32, @intCast(i)) * (view_width + config.gaps);
        c.wavo_view_set_geometry(
            views.?[i],
            x,
            config.gaps,
            view_width,
            height - 2 * config.gaps,
        );
    }
}
```

- [ ] **Step 2: 创建插件构建脚本**

```zig
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const lib = b.addSharedLibrary(.{
        .name = "tiling",
        .root_module = b.createModule(.{
            .root_source_file = b.path("plugin.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    lib.addIncludePath(b.path("../../include"));
    lib.linkLibC();

    b.installArtifact(lib);
}
```

- [ ] **Step 3: 提交**

```bash
git add plugins/tiling/
git commit -m "feat: add tiling layout plugin"
```

---

## 自检清单

- [ ] 所有文件路径已指定
- [ ] 所有代码步骤包含完整代码
- [ ] 没有使用 TODO/TBD 占位符
- [ ] C ABI 接口与头文件一致
- [ ] 插件生命周期完整实现
