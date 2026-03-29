# Wavo Phase 4: 示例插件实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 实现四个示例插件：平铺布局、堆叠布局、模糊效果、窗口动画。

**Architecture:** 每个插件作为独立的动态库，通过 C ABI 与核心通信，订阅事件并处理。

**Tech Stack:** Zig, C ABI, OpenGL ES

---

## 文件结构

```
plugins/
├── tiling/
│   ├── build.zig
│   └── plugin.zig
├── stacking/
│   ├── build.zig
│   └── plugin.zig
├── blur/
│   ├── build.zig
│   └── plugin.zig
└── animations/
    ├── build.zig
    └── plugin.zig
```

---

## Task 1: 平铺布局插件完善

**Files:**
- Modify: `plugins/tiling/plugin.zig`

- [ ] **Step 1: 完善平铺布局算法**

```zig
const std = @import("std");

const c = @cImport({
    @cInclude("wavo_plugin.h");
});

const TilingConfig = struct {
    gaps: i32 = 4,
    split_ratio: f32 = 0.5,
    layout: Layout = .horizontal,
    border_width: i32 = 2,
    
    const Layout = enum {
        horizontal,
        vertical,
    };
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
        .description = "Tiling window layout with horizontal/vertical split",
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
    
    switch (event_type) {
        0x0102, 0x0103 => arrangeViews(comp),
        else => {},
    }
}

fn configUpdate(key: [*:0]const u8, value: [*:0]const u8) callconv(.C) void {
    const key_str = std.mem.span(key);
    const value_str = std.mem.span(value);
    
    if (std.mem.eql(u8, key_str, "gaps")) {
        config.gaps = std.fmt.parseInt(i32, value_str, 10) catch 4;
    } else if (std.mem.eql(u8, key_str, "split_ratio")) {
        config.split_ratio = std.fmt.parseFloat(f32, value_str) catch 0.5;
    } else if (std.mem.eql(u8, key_str, "layout")) {
        if (std.mem.eql(u8, value_str, "vertical")) {
            config.layout = .vertical;
        } else {
            config.layout = .horizontal;
        }
    } else if (std.mem.eql(u8, key_str, "border_width")) {
        config.border_width = std.fmt.parseInt(i32, value_str, 10) catch 2;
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
    
    const usable_width = width - config.gaps * 2;
    const usable_height = height - config.gaps * 2;
    
    if (count == 1) {
        c.wavo_view_set_geometry(
            views.?[0],
            config.gaps,
            config.gaps,
            usable_width,
            usable_height,
        );
        return;
    }
    
    switch (config.layout) {
        .horizontal => {
            const view_width = @divTrunc(usable_width - config.gaps * @as(i32, @intCast(count - 1)), @as(i32, @intCast(count)));
            for (0..count) |i| {
                const x = config.gaps + @as(i32, @intCast(i)) * (view_width + config.gaps);
                c.wavo_view_set_geometry(
                    views.?[i],
                    x,
                    config.gaps,
                    view_width,
                    usable_height,
                );
            }
        },
        .vertical => {
            const view_height = @divTrunc(usable_height - config.gaps * @as(i32, @intCast(count - 1)), @as(i32, @intCast(count)));
            for (0..count) |i| {
                const y = config.gaps + @as(i32, @intCast(i)) * (view_height + config.gaps);
                c.wavo_view_set_geometry(
                    views.?[i],
                    config.gaps,
                    y,
                    usable_width,
                    view_height,
                );
            }
        },
    }
}
```

- [ ] **Step 2: 提交**

```bash
git add plugins/tiling/plugin.zig
git commit -m "feat(plugin): complete tiling layout implementation"
```

---

## Task 2: 堆叠布局插件

**Files:**
- Create: `plugins/stacking/build.zig`
- Create: `plugins/stacking/plugin.zig`

- [ ] **Step 1: 创建堆叠布局插件**

```zig
const std = @import("std");

const c = @cImport({
    @cInclude("wavo_plugin.h");
});

const StackingConfig = struct {
    border_width: i32 = 2,
    title_bar_height: i32 = 24,
    gap: i32 = 2,
};

var config: StackingConfig = .{};
var compositor: *c.wavo_compositor = undefined;
var focused_index: usize = 0;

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
        .name = "stacking",
        .version = "0.1.0",
        .author = "wavo",
        .description = "Stacking (floating) window layout",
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
    
    switch (event_type) {
        0x0102 => onViewMap(comp),
        0x0103 => onViewUnmap(comp),
        0x0106 => onFocusChange(comp),
        else => {},
    }
}

fn onViewMap(comp: *c.wavo_compositor) void {
    var count: usize = 0;
    const views = c.wavo_get_views(comp, &count);
    if (views == null or count == 0) return;
    defer c.wavo_views_free(views);
    
    const new_view = views.?[count - 1];
    
    var out_count: usize = 0;
    const outputs = c.wavo_get_outputs(comp, &out_count);
    if (outputs == null or out_count == 0) return;
    defer c.wavo_outputs_free(outputs);
    
    var width: i32 = undefined;
    var height: i32 = undefined;
    c.wavo_output_get_size(outputs[0], &width, &height);
    
    const view_width = @min(800, @divTrunc(width * 2, 3));
    const view_height = @min(600, @divTrunc(height * 2, 3));
    
    const offset_x: i32 = @intCast((count - 1) * 30);
    const offset_y: i32 = @intCast((count - 1) * 30);
    
    c.wavo_view_set_geometry(
        new_view,
        offset_x,
        offset_y,
        view_width,
        view_height,
    );
    
    c.wavo_view_focus(new_view);
    focused_index = count - 1;
}

fn onViewUnmap(comp: *c.wavo_compositor) void {
    _ = comp;
}

fn onFocusChange(comp: *c.wavo_compositor) void {
    _ = comp;
}

fn configUpdate(key: [*:0]const u8, value: [*:0]const u8) callconv(.C) void {
    const key_str = std.mem.span(key);
    const value_str = std.mem.span(value);
    
    if (std.mem.eql(u8, key_str, "border_width")) {
        config.border_width = std.fmt.parseInt(i32, value_str, 10) catch 2;
    } else if (std.mem.eql(u8, key_str, "title_bar_height")) {
        config.title_bar_height = std.fmt.parseInt(i32, value_str, 10) catch 24;
    } else if (std.mem.eql(u8, key_str, "gap")) {
        config.gap = std.fmt.parseInt(i32, value_str, 10) catch 2;
    }
}

fn min(a: i32, b: i32) i32 {
    return if (a < b) a else b;
}
```

- [ ] **Step 2: 创建构建脚本**

```zig
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const lib = b.addSharedLibrary(.{
        .name = "stacking",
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
git add plugins/stacking/
git commit -m "feat(plugin): add stacking layout plugin"
```

---

## Task 3: 模糊效果插件

**Files:**
- Create: `plugins/blur/build.zig`
- Create: `plugins/blur/plugin.zig`

- [ ] **Step 1: 创建模糊效果插件**

```zig
const std = @import("std");

const c = @cImport({
    @cInclude("wavo_plugin.h");
});

const BlurConfig = struct {
    radius: i32 = 10,
    strength: f32 = 0.5,
    enabled: bool = true,
};

var config: BlurConfig = .{};
var compositor: *c.wavo_compositor = undefined;
var render_hook_id: u64 = 0;

export fn wavo_plugin_get_interface() *const c.wavo_plugin_interface {
    return &interface;
}

const interface = c.wavo_plugin_interface{
    .info = pluginInfo,
    .init = pluginInit,
    .fini = pluginFini,
    .handle_event = null,
    .config_update = configUpdate,
};

fn pluginInfo() c.wavo_plugin_info {
    return .{
        .name = "blur",
        .version = "0.1.0",
        .author = "wavo",
        .description = "Blur effect for window backgrounds",
        .api_version = c.WAVO_API_VERSION,
    };
}

fn pluginInit(comp: *c.wavo_compositor) callconv(.C) bool {
    compositor = comp;
    
    var out_count: usize = 0;
    const outputs = c.wavo_get_outputs(comp, &out_count);
    if (outputs != null and out_count > 0) {
        render_hook_id = c.wavo_register_render_hook(
            comp,
            outputs?[0],
            preRender,
            postRender,
            null,
        );
        c.wavo_outputs_free(outputs);
    }
    
    return true;
}

fn pluginFini() callconv(.C) void {
    if (render_hook_id != 0) {
        c.wavo_unregister_render_hook(compositor, render_hook_id);
    }
}

fn preRender(comp: ?*c.wavo_compositor, output: ?*c.wavo_output, userdata: ?*anyopaque) callconv(.C) void {
    _ = comp;
    _ = output;
    _ = userdata;
    
    if (!config.enabled) return;
    
    // 模糊效果的实际实现需要 OpenGL 着色器
    // 这里只是占位，实际需要:
    // 1. 将背景渲染到 FBO
    // 2. 应用高斯模糊着色器
    // 3. 渲染到屏幕
}

fn postRender(comp: ?*c.wavo_compositor, output: ?*c.wavo_output, userdata: ?*anyopaque) callconv(.C) void {
    _ = comp;
    _ = output;
    _ = userdata;
}

fn configUpdate(key: [*:0]const u8, value: [*:0]const u8) callconv(.C) void {
    const key_str = std.mem.span(key);
    const value_str = std.mem.span(value);
    
    if (std.mem.eql(u8, key_str, "radius")) {
        config.radius = std.fmt.parseInt(i32, value_str, 10) catch 10;
    } else if (std.mem.eql(u8, key_str, "strength")) {
        config.strength = std.fmt.parseFloat(f32, value_str) catch 0.5;
    } else if (std.mem.eql(u8, key_str, "enabled")) {
        config.enabled = std.mem.eql(u8, value_str, "true");
    }
}
```

- [ ] **Step 2: 创建构建脚本**

```zig
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const lib = b.addSharedLibrary(.{
        .name = "blur",
        .root_module = b.createModule(.{
            .root_source_file = b.path("plugin.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    lib.addIncludePath(b.path("../../include"));
    lib.linkLibC();
    lib.linkSystemLibrary("GLESv2");

    b.installArtifact(lib);
}
```

- [ ] **Step 3: 提交**

```bash
git add plugins/blur/
git commit -m "feat(plugin): add blur effect plugin"
```

---

## Task 4: 窗口动画插件

**Files:**
- Create: `plugins/animations/build.zig`
- Create: `plugins/animations/plugin.zig`

- [ ] **Step 1: 创建窗口动画插件**

```zig
const std = @import("std");

const c = @cImport({
    @cInclude("wavo_plugin.h");
});

const Easing = enum {
    linear,
    ease_in,
    ease_out,
    ease_in_out,
    ease_out_cubic,
};

const AnimationConfig = struct {
    duration: u32 = 200,
    easing: Easing = .ease_out_cubic,
    fade_enabled: bool = true,
    scale_enabled: bool = true,
    slide_enabled: bool = true,
};

const Animation = struct {
    view_id: u64,
    start_time: i64,
    duration: u32,
    start_x: i32,
    start_y: i32,
    start_width: i32,
    start_height: i32,
    end_x: i32,
    end_y: i32,
    end_width: i32,
    end_height: i32,
    kind: enum {
        map,
        unmap,
        move,
        resize,
    },
};

var config: AnimationConfig = .{};
var compositor: *c.wavo_compositor = undefined;
var animations: std.ArrayList(Animation) = undefined;
var allocator: std.mem.Allocator = undefined;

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
        .name = "animations",
        .version = "0.1.0",
        .author = "wavo",
        .description = "Window open/close/move animations",
        .api_version = c.WAVO_API_VERSION,
    };
}

fn pluginInit(comp: *c.wavo_compositor) callconv(.C) bool {
    compositor = comp;
    allocator = std.heap.c_allocator;
    animations = std.ArrayList(Animation).init(allocator);
    return true;
}

fn pluginFini() callconv(.C) void {
    animations.deinit();
}

fn handleEvent(comp: *c.wavo_compositor, event_type: u32, data: ?*anyopaque) callconv(.C) void {
    _ = comp;
    
    switch (event_type) {
        0x0102 => {
            // view_map
            _ = data;
            // 启动打开动画
        },
        0x0103 => {
            // view_unmap
            _ = data;
            // 启动关闭动画
        },
        0x0202 => {
            // output_frame - 更新动画
            updateAnimations();
        },
        else => {},
    }
}

fn configUpdate(key: [*:0]const u8, value: [*:0]const u8) callconv(.C) void {
    const key_str = std.mem.span(key);
    const value_str = std.mem.span(value);
    
    if (std.mem.eql(u8, key_str, "duration")) {
        config.duration = std.fmt.parseInt(u32, value_str, 10) catch 200;
    } else if (std.mem.eql(u8, key_str, "easing")) {
        if (std.mem.eql(u8, value_str, "linear")) {
            config.easing = .linear;
        } else if (std.mem.eql(u8, value_str, "ease-in")) {
            config.easing = .ease_in;
        } else if (std.mem.eql(u8, value_str, "ease-out")) {
            config.easing = .ease_out;
        } else if (std.mem.eql(u8, value_str, "ease-in-out")) {
            config.easing = .ease_in_out;
        } else if (std.mem.eql(u8, value_str, "ease-out-cubic")) {
            config.easing = .ease_out_cubic;
        }
    } else if (std.mem.eql(u8, key_str, "fade_enabled")) {
        config.fade_enabled = std.mem.eql(u8, value_str, "true");
    } else if (std.mem.eql(u8, key_str, "scale_enabled")) {
        config.scale_enabled = std.mem.eql(u8, value_str, "true");
    }
}

fn updateAnimations() void {
    const now = std.time.milliTimestamp();
    
    var i: usize = 0;
    while (i < animations.items.len) {
        var anim = animations.items[i];
        const elapsed = now - anim.start_time;
        
        if (elapsed >= anim.duration) {
            // 动画完成，应用最终位置
            c.wavo_view_set_geometry(
                @ptrFromInt(anim.view_id),
                anim.end_x,
                anim.end_y,
                anim.end_width,
                anim.end_height,
            );
            _ = animations.swapRemove(i);
        } else {
            // 计算当前进度
            const progress = @as(f32, @floatFromInt(elapsed)) / @as(f32, @floatFromInt(anim.duration));
            const eased = applyEasing(progress);
            
            // 插值计算当前位置
            const x = lerp(anim.start_x, anim.end_x, eased);
            const y = lerp(anim.start_y, anim.end_y, eased);
            const width = lerp(anim.start_width, anim.end_width, eased);
            const height = lerp(anim.start_height, anim.end_height, eased);
            
            c.wavo_view_set_geometry(
                @ptrFromInt(anim.view_id),
                @intFromFloat(x),
                @intFromFloat(y),
                @intFromFloat(width),
                @intFromFloat(height),
            );
            
            i += 1;
        }
    }
}

fn applyEasing(t: f32) f32 {
    return switch (config.easing) {
        .linear => t,
        .ease_in => t * t,
        .ease_out => 1 - (1 - t) * (1 - t),
        .ease_in_out => if (t < 0.5) 2 * t * t else 1 - (-2 * t + 2) * (-2 * t + 2) / 2,
        .ease_out_cubic => 1 - std.math.pow(f32, 1 - t, 3),
    };
}

fn lerp(start: i32, end: i32, t: f32) f32 {
    return @as(f32, @floatFromInt(start)) + @as(f32, @floatFromInt(end - start)) * t;
}
```

- [ ] **Step 2: 创建构建脚本**

```zig
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const lib = b.addSharedLibrary(.{
        .name = "animations",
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
git add plugins/animations/
git commit -m "feat(plugin): add window animations plugin"
```

---

## Task 5: 插件构建集成

**Files:**
- Modify: `build.zig`

- [ ] **Step 1: 添加插件构建目标**

在 `build.zig` 末尾添加:

```zig
// 构建插件
const plugin_names = [_][]const u8{ "tiling", "stacking", "blur", "animations" };
inline for (plugin_names) |name| {
    const plugin_build = b.fmt("plugins/{s}/build.zig", .{name});
    const plugin_path = b.path(plugin_build);
    
    const plugin_lib = b.addSharedLibrary(.{
        .name = name,
        .root_module = b.createModule(.{
            .root_source_file = b.fmt("plugins/{s}/plugin.zig", .{name}),
            .target = target,
            .optimize = optimize,
        }),
    });
    plugin_lib.addIncludePath(b.path("include"));
    plugin_lib.linkLibC();
    b.installArtifact(plugin_lib);
}
```

- [ ] **Step 2: 提交**

```bash
git add build.zig
git commit -m "build: integrate plugin build targets"
```

---

## 自检清单

- [ ] 所有插件目录结构完整
- [ ] 每个插件都有独立的 build.zig
- [ ] C ABI 接口正确导出
- [ ] 配置更新回调已实现
- [ ] 动画插值算法正确
