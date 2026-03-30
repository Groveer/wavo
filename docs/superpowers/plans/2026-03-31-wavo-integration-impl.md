# Wavo Integration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 整合 tinywl 核心与 wavo 设计架构，创建功能完整的 Wayland compositor

**Architecture:** 分层重构 - 将 main.zig 的 tinywl 实现重构为 server.zig，集成 EventBus、PluginManager、Config 子系统，插件通过 C ABI 深度控制布局和渲染。

**Tech Stack:** Zig 0.15.2, zig-wlroots 0.20, wlroots 0.20, zig-wayland, zig-xkbcommon, zig-pixman

---

## File Structure

### 新建文件
- `src/server.zig` - Server 结构和核心逻辑（从 main.zig 重构）
- `src/view.zig` - View 管理（从 main.zig 提取 Toplevel）
- `src/output.zig` - Output 管理（从 main.zig 提取）
- `src/keyboard.zig` - Keyboard 管理（从 main.zig 提取）
- `src/cursor.zig` - Cursor 管理（从 main.zig 提取）

### 修改文件
- `src/main.zig` - 简化为入口点，创建 Server
- `src/event_bus.zig` - 更新事件类型
- `src/plugin_manager.zig` - 集成新事件系统
- `src/plugin_api.zig` - 实现导出的 C API
- `include/wavo_plugin.h` - 更新插件接口
- `config/default.toml` - 更新配置结构

---

## Phase 1: 核心重构

### Task 1: 提取 View 结构

**Files:**
- Create: `src/view.zig`
- Modify: `src/main.zig:487-568` (提取 Toplevel)

- [ ] **Step 1: 创建 view.zig 文件**
创建 `src/view.zig`，从 main.zig 提取 Toplevel 结构并重命名为 View：

```zig
// src/view.zig
const std = @import("std");
const wl = @import("wayland").server.wl;
const wlr = @import("wlroots");

const Server = @import("server.zig").Server;

pub const View = struct {
    server: *Server,
    link: wl.list.Link = undefined,
    xdg_toplevel: *wlr.XdgToplevel,
    scene_tree: *wlr.SceneTree,

    x: i32 = 0,
    y: i32 = 0,
    is_floating: bool = false,
    is_fullscreen: bool = false,

    commit: wl.Listener(*wlr.Surface) = .init(handleCommit),
    map: wl.Listener(void) = .init(handleMap),
    unmap: wl.Listener(void) = .init(handleUnmap),
    destroy: wl.Listener(void) = .init(handleDestroy),
    request_move: wl.Listener(*wlr.XdgToplevel.event.Move) = .init(handleRequestMove),
    request_resize: wl.Listener(*wlr.XdgToplevel.event.Resize) = .init(handleRequestResize),

    const Self = @This();

    pub fn create(server: *Server, xdg_toplevel: *wlr.XdgToplevel) !*View {
        const gpa = std.heap.c_allocator;
        const view = try gpa.create(View);
        errdefer gpa.destroy(view);

        const xdg_surface = xdg_toplevel.base;
        const scene_tree = server.scene.tree.createSceneXdgSurface(xdg_surface) catch {
            gpa.destroy(view);
            std.log.err("failed to allocate scene tree for view", .{});
            return error.OutOfMemory;
        };

        view.* = .{
            .server = server,
            .xdg_toplevel = xdg_toplevel,
            .scene_tree = scene_tree,
        };

        scene_tree.node.data = view;
        xdg_surface.data = scene_tree;

        xdg_surface.surface.events.commit.add(&view.commit);
        xdg_surface.surface.events.map.add(&view.map);
        xdg_surface.surface.events.unmap.add(&view.unmap);
        xdg_toplevel.events.destroy.add(&view.destroy);
        xdg_toplevel.events.request_move.add(&view.request_move);
        xdg_toplevel.events.request_resize.add(&view.request_resize);

        return view;
    }

    pub fn destroy(view: *Self) void {
        view.commit.link.remove();
        view.map.link.remove();
        view.unmap.link.remove();
        view.destroy.link.remove();
        view.request_move.link.remove();
        view.request_resize.link.remove();

        const gpa = std.heap.c_allocator;
        gpa.destroy(view);
    }

    pub fn close(view: *Self) void {
        view.xdg_toplevel.sendClose();
    }

    pub fn focus(view: *Self) void {
        const server = view.server;
        if (server.seat.keyboard_state.focused_surface) |previous_surface| {
            if (previous_surface == view.xdg_toplevel.base.surface) return;
            if (wlr.XdgSurface.tryFromWlrSurface(previous_surface)) |xdg_surface| {
                _ = xdg_surface.role_data.toplevel.?.setActivated(false);
            }
        }

        view.scene_tree.node.raiseToTop();
        view.link.remove();
        server.views.prepend(view);

        _ = view.xdg_toplevel.setActivated(true);

        const wlr_keyboard = server.seat.getKeyboard() orelse return;
        server.seat.keyboardNotifyEnter(
            view.xdg_toplevel.base.surface,
            wlr_keyboard.keycodes[0..wlr_keyboard.num_keycodes],
            &wlr_keyboard.modifiers,
        );

        server.focused_view = view;
    }

    pub fn setGeometry(view: *Self, x: i32, y: i32, width: u32, height: u32) void {
        view.x = x;
        view.y = y;
        view.scene_tree.node.setPosition(x, y);
        _ = view.xdg_toplevel.setSize(@intCast(width), @intCast(height));
    }

    fn handleCommit(listener: *wl.Listener(*wlr.Surface), _: *wlr.Surface) void {
        const view: *View = @fieldParentPtr("commit", listener);
        if (view.xdg_toplevel.base.initial_commit) {
            _ = view.xdg_toplevel.setSize(0, 0);
        }
    }

    fn handleMap(listener: *wl.Listener(void)) void {
        const view: *View = @fieldParentPtr("map", listener);
        view.server.views.prepend(view);
        view.focus();
    }

    fn handleUnmap(listener: *wl.Listener(void)) void {
        const view: *View = @fieldParentPtr("unmap", listener);
        view.link.remove();
        if (view.server.focused_view == view) {
            view.server.focused_view = null;
        }
    }

    fn handleDestroy(listener: *wl.Listener(void)) void {
        const view: *View = @fieldParentPtr("destroy", listener);
        view.destroy();
    }

    fn handleRequestMove(
        listener: *wl.Listener(*wlr.XdgToplevel.event.Move),
        _: *wlr.XdgToplevel.event.Move,
    ) void {
        const view: *View = @fieldParentPtr("request_move", listener);
        const server = view.server;
        server.grabbed_view = view;
        server.cursor_mode = .move;
        server.grab_x = server.cursor.x - @as(f64, @floatFromInt(view.x));
        server.grab_y = server.cursor.y - @as(f64, @floatFromInt(view.y));
    }

    fn handleRequestResize(
        listener: *wl.Listener(*wlr.XdgToplevel.event.Resize),
        event: *wlr.XdgToplevel.event.Resize,
    ) void {
        const view: *View = @fieldParentPtr("request_resize", listener);
        const server = view.server;

        server.grabbed_view = view;
        server.cursor_mode = .resize;
        server.resize_edges = event.edges;

        const box = view.xdg_toplevel.base.geometry;

        const border_x = view.x + box.x + if (event.edges.right) box.width else 0;
        const border_y = view.y + box.y + if (event.edges.bottom) box.height else 0;
        server.grab_x = server.cursor.x - @as(f64, @floatFromInt(border_x));
        server.grab_y = server.cursor.y - @as(f64, @floatFromInt(border_y));

        server.grab_box = box;
        server.grab_box.x += view.x;
        server.grab_box.y += view.y;
    }
};
```

- [ ] **Step 2: 验证编译**
Run: `zig build 2>&1 | head -20`
Expected: 编译成功（view.zig 被编译，可能有未使用的警告）

- [ ] **Step 3: 提交**
```bash
git add src/view.zig
git commit -m "feat: extract View structure from main.zig"
```

---

### Task 2: 提取 Output 结构

**Files:**
- Create: `src/output.zig`
- Modify: `src/main.zig:431-485` (提取 Output)

- [ ] **Step 1: 创建 output.zig 文件**
创建 `src/output.zig`，从 main.zig 提取 Output 结构：

```zig
// src/output.zig
const std = @import("std");
const posix = std.posix;
const wl = @import("wayland").server.wl;
const wlr = @import("wlroots");

const Server = @import("server.zig").Server;

pub const Output = struct {
    server: *Server,
    wlr_output: *wlr.Output,

    frame: wl.Listener(*wlr.Output) = .init(handleFrame),
    request_state: wl.Listener(*wlr.Output.event.RequestState) = .init(handleRequestState),
    destroy: wl.Listener(*wlr.Output) = .init(handleDestroy),

    const Self = @This();

    pub fn create(server: *Server, wlr_output: *wlr.Output) !*Output {
        const gpa = std.heap.c_allocator;
        const output = try gpa.create(Output);

        output.* = .{
            .server = server,
            .wlr_output = wlr_output,
        };

        wlr_output.events.frame.add(&output.frame);
        wlr_output.events.request_state.add(&output.request_state);
        wlr_output.events.destroy.add(&output.destroy);

        const layout_output = try server.output_layout.addAuto(wlr_output);

        const scene_output = try server.scene.createSceneOutput(wlr_output);
        server.scene_output_layout.addOutput(layout_output, scene_output);

        return output;
    }

    pub fn destroy(output: *Self) void {
        output.frame.link.remove();
        output.request_state.link.remove();
        output.destroy.link.remove();

        const gpa = std.heap.c_allocator;
        gpa.destroy(output);
    }

    fn handleFrame(listener: *wl.Listener(*wlr.Output), _: *wlr.Output) void {
        const output: *Output = @fieldParentPtr("frame", listener);

        const scene_output = output.server.scene.getSceneOutput(output.wlr_output).?;
        _ = scene_output.commit(null);

        var now = posix.clock_gettime(posix.CLOCK.MONOTONIC) catch @panic("CLOCK_MONOTONIC not supported");
        scene_output.sendFrameDone(&now);
    }

    fn handleRequestState(
        listener: *wl.Listener(*wlr.Output.event.RequestState),
        event: *wlr.Output.event.RequestState,
    ) void {
        const output: *Output = @fieldParentPtr("request_state", listener);
        _ = output.wlr_output.commitState(event.state);
    }

    fn handleDestroy(listener: *wl.Listener(*wlr.Output), _: *wlr.Output) void {
        const output: *Output = @fieldParentPtr("destroy", listener);
        output.destroy();
    }
};
```

- [ ] **Step 2: 验证编译**
Run: `zig build 2>&1 | head -20`
Expected: 编译成功

- [ ] **Step 3: 提交**
```bash
git add src/output.zig
git commit -m "feat: extract Output structure from main.zig"
```

---

### Task 3: 提取 Keyboard 结构

**Files:**
- Create: `src/keyboard.zig`
- Modify: `src/main.zig:593-668` (提取 Keyboard)

- [ ] **Step 1: 创建 keyboard.zig 文件**
创建 `src/keyboard.zig`：

```zig
// src/keyboard.zig
const std = @import("std");
const wl = @import("wayland").server.wl;
const wlr = @import("wlroots");
const xkb = @import("xkbcommon");

const Server = @import("server.zig").Server;

pub const Keyboard = struct {
    server: *Server,
    link: wl.list.Link = undefined,
    device: *wlr.InputDevice,

    modifiers: wl.Listener(*wlr.Keyboard) = .init(handleModifiers),
    key: wl.Listener(*wlr.Keyboard.event.Key) = .init(handleKey),
    destroy: wl.Listener(*wlr.InputDevice) = .init(handleDestroy),

    const Self = @This();

    pub fn create(server: *Server, device: *wlr.InputDevice) !*Keyboard {
        const gpa = std.heap.c_allocator;
        const keyboard = try gpa.create(Keyboard);
        errdefer gpa.destroy(keyboard);

        keyboard.* = .{
            .server = server,
            .device = device,
        };

        const context = xkb.Context.new(.no_flags) orelse return error.ContextFailed;
        defer context.unref();
        const keymap = xkb.Keymap.newFromNames(context, null, .no_flags) orelse return error.KeymapFailed;
        defer keymap.unref();

        const wlr_keyboard = device.toKeyboard();
        if (!wlr_keyboard.setKeymap(keymap)) return error.SetKeymapFailed;
        wlr_keyboard.setRepeatInfo(25, 600);

        wlr_keyboard.events.modifiers.add(&keyboard.modifiers);
        wlr_keyboard.events.key.add(&keyboard.key);
        device.events.destroy.add(&keyboard.destroy);

        server.seat.setKeyboard(wlr_keyboard);
        server.keyboards.append(keyboard);

        return keyboard;
    }

    pub fn destroy(keyboard: *Self) void {
        keyboard.link.remove();
        keyboard.modifiers.link.remove();
        keyboard.key.link.remove();
        keyboard.destroy.link.remove();

        const gpa = std.heap.c_allocator;
        gpa.destroy(keyboard);
    }

    fn handleModifiers(listener: *wl.Listener(*wlr.Keyboard), wlr_keyboard: *wlr.Keyboard) void {
        const keyboard: *Keyboard = @fieldParentPtr("modifiers", listener);
        keyboard.server.seat.setKeyboard(wlr_keyboard);
        keyboard.server.seat.keyboardNotifyModifiers(&wlr_keyboard.modifiers);
    }

    fn handleKey(listener: *wl.Listener(*wlr.Keyboard.event.Key), event: *wlr.Keyboard.event.Key) void {
        const keyboard: *Keyboard = @fieldParentPtr("key", listener);
        const server = keyboard.server;
        const wlr_keyboard = keyboard.device.toKeyboard();

        // Translate libinput keycode -> xkbcommon
        const keycode = event.keycode + 8;

        var handled = false;
        if (wlr_keyboard.getModifiers().alt and event.state == .pressed) {
            for (wlr_keyboard.xkb_state.?.keyGetSyms(keycode)) |sym| {
                if (server.handleKeybind(sym)) {
                    handled = true;
                    break;
                }
            }
        }

        if (!handled) {
            server.seat.setKeyboard(wlr_keyboard);
            server.seat.keyboardNotifyKey(event.time_msec, event.keycode, event.state);
        }
    }

    fn handleDestroy(listener: *wl.Listener(*wlr.InputDevice), _: *wlr.InputDevice) void {
        const keyboard: *Keyboard = @fieldParentPtr("destroy", listener);
        keyboard.destroy();
    }
};
```

- [ ] **Step 2: 验证编译**
Run: `zig build 2>&1 | head -20`
Expected: 编译成功

- [ ] **Step 3: 提交**
```bash
git add src/keyboard.zig
git commit -m "feat: extract Keyboard structure from main.zig"
```

---

### Task 4: 提取 Cursor 管理

**Files:**
- Create: `src/cursor.zig`
- Modify: `src/main.zig:306-411` (提取 cursor 相关函数)

- [ ] **Step 1: 创建 cursor.zig 文件**
创建 `src/cursor.zig`：

```zig
// src/cursor.zig
const std = @import("std");
const wl = @import("wayland").server.wl;
const wlr = @import("wlroots");

const Server = @import("server.zig").Server;
const View = @import("view.zig").View;

pub const CursorMode = enum {
    passthrough,
    move,
    resize,
};

pub const ViewAtResult = struct {
    view: *View,
    surface: *wlr.Surface,
    sx: f64,
    sy: f64,
};

pub fn viewAt(server: *Server, lx: f64, ly: f64) ?ViewAtResult {
    var sx: f64 = undefined;
    var sy: f64 = undefined;
    if (server.scene.tree.node.at(lx, ly, &sx, &sy)) |node| {
        if (node.type != .buffer) return null;
        const scene_buffer = wlr.SceneBuffer.fromNode(node);
        const scene_surface = wlr.SceneSurface.tryFromBuffer(scene_buffer) orelse return null;

        var it: ?*wlr.SceneTree = node.parent;
        while (it) |n| : (it = n.node.parent) {
            if (@as(?*View, @ptrCast(@alignCast(n.node.data)))) |view| {
                return ViewAtResult{
                    .view = view,
                    .surface = scene_surface.surface,
                    .sx = sx,
                    .sy = sy,
                };
            }
        }
    }
    return null;
}

pub fn processCursorMotion(server: *Server, time_msec: u32) void {
    switch (server.cursor_mode) {
        .passthrough => if (viewAt(server, server.cursor.x, server.cursor.y)) |res| {
            server.seat.pointerNotifyEnter(res.surface, res.sx, res.sy);
            server.seat.pointerNotifyMotion(time_msec, res.sx, res.sy);
        } else {
            server.cursor.setXcursor(server.cursor_mgr, "default");
            server.seat.pointerClearFocus();
        },
        .move => {
            const view = server.grabbed_view orelse return;
            view.x = @as(i32, @intFromFloat(server.cursor.x - server.grab_x));
            view.y = @as(i32, @intFromFloat(server.cursor.y - server.grab_y));
            view.scene_tree.node.setPosition(view.x, view.y);
        },
        .resize => {
            const view = server.grabbed_view orelse return;
            const border_x = @as(i32, @intFromFloat(server.cursor.x - server.grab_x));
            const border_y = @as(i32, @intFromFloat(server.cursor.y - server.grab_y));

            var new_left = server.grab_box.x;
            var new_right = server.grab_box.x + server.grab_box.width;
            var new_top = server.grab_box.y;
            var new_bottom = server.grab_box.y + server.grab_box.height;

            if (server.resize_edges.top) {
                new_top = border_y;
                if (new_top >= new_bottom)
                    new_top = new_bottom - 1;
            } else if (server.resize_edges.bottom) {
                new_bottom = border_y;
                if (new_bottom <= new_top)
                    new_bottom = new_top + 1;
            }

            if (server.resize_edges.left) {
                new_left = border_x;
                if (new_left >= new_right)
                    new_left = new_right - 1;
            } else if (server.resize_edges.right) {
                new_right = border_x;
                if (new_right <= new_left)
                    new_right = new_left + 1;
            }

            view.x = new_left - view.xdg_toplevel.base.geometry.x;
            view.y = new_top - view.xdg_toplevel.base.geometry.y;
            view.scene_tree.node.setPosition(view.x, view.y);

            const new_width = new_right - new_left;
            const new_height = new_bottom - new_top;
            _ = view.xdg_toplevel.setSize(new_width, new_height);
        },
    }
}

pub fn initCursorHandlers(server: *Server) void {
    server.cursor.events.motion.add(&server.cursor_motion);
    server.cursor.events.motion_absolute.add(&server.cursor_motion_absolute);
    server.cursor.events.button.add(&server.cursor_button);
    server.cursor.events.axis.add(&server.cursor_axis);
    server.cursor.events.frame.add(&server.cursor_frame);
}

pub fn handleCursorMotion(server: *Server, delta_x: f64, delta_y: f64, time_msec: u32) void {
    server.cursor.move(null, delta_x, delta_y);
    processCursorMotion(server, time_msec);
}

pub fn handleCursorMotionAbsolute(server: *Server, x: f64, y: f64, time_msec: u32) void {
    server.cursor.warp(null, x, y);
    processCursorMotion(server, time_msec);
}

pub fn handleCursorButton(server: *Server, time_msec: u32, button: u32, state: wlr.ButtonState) void {
    _ = server.seat.pointerNotifyButton(time_msec, button, state);
    if (state == .released) {
        server.cursor_mode = .passthrough;
    } else if (viewAt(server, server.cursor.x, server.cursor.y)) |res| {
        res.view.focus();
    }
}

pub fn handleCursorAxis(server: *Server, time_msec: u32, orientation: wlr.AxisOrientation, delta: f64) void {
    server.seat.pointerNotifyAxis(time_msec, orientation, delta, 0, .wheel, .same_as_source);
}

pub fn handleCursorFrame(server: *Server) void {
    server.seat.pointerNotifyFrame();
}
```

- [ ] **Step 2: 验证编译**
Run: `zig build 2>&1 | head -20`
Expected: 编译成功

- [ ] **Step 3: 提交**
```bash
git add src/cursor.zig
git commit -m "feat: extract cursor management to cursor.zig"
```

---

### Task 5: 创建 Server 结构

**Files:**
- Create: `src/server.zig`
- Modify: `src/main.zig` (重构为使用 Server)

- [ ] **Step 1: 创建 server.zig 文件**
创建 `src/server.zig`，整合所有组件：

```zig
// src/server.zig
const std = @import("std");
const posix = std.posix;
const wl = @import("wayland").server.wl;
const wlr = @import("wlroots");
const xkb = @import("xkbcommon");

const View = @import("view.zig").View;
const Output = @import("output.zig").Output;
const Keyboard = @import("keyboard.zig").Keyboard;
const cursor = @import("cursor.zig");
const CursorMode = cursor.CursorMode;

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
    new_output: wl.Listener(*wlr.Output) = .init(handleNewOutput),

    // === 窗口管理 ===
    xdg_shell: *wlr.XdgShell,
    new_xdg_toplevel: wl.Listener(*wlr.XdgToplevel) = .init(handleNewXdgToplevel),
    new_xdg_popup: wl.Listener(*wlr.XdgPopup) = .init(handleNewXdgPopup),
    views: wl.list.Head(View, .link) = undefined,
    focused_view: ?*View = null,

    // === 输入管理 ===
    seat: *wlr.Seat,
    new_input: wl.Listener(*wlr.InputDevice) = .init(handleNewInput),
    request_set_cursor: wl.Listener(*wlr.Seat.event.RequestSetCursor) = .init(handleRequestSetCursor),
    request_set_selection: wl.Listener(*wlr.Seat.event.RequestSetSelection) = .init(handleRequestSetSelection),
    keyboards: wl.list.Head(Keyboard, .link) = undefined,

    // === Cursor ===
    cursor_mode: CursorMode = .passthrough,
    grabbed_view: ?*View = null,
    grab_x: f64 = 0,
    grab_y: f64 = 0,
    grab_box: wlr.Box = undefined,
    resize_edges: wlr.Edges = .{},

    cursor: *wlr.Cursor,
    cursor_mgr: *wlr.XcursorManager,
    cursor_motion: wl.Listener(*wlr.Pointer.event.Motion) = .init(handleCursorMotion),
    cursor_motion_absolute: wl.Listener(*wlr.Pointer.event.MotionAbsolute) = .init(handleCursorMotionAbsolute),
    cursor_button: wl.Listener(*wlr.Pointer.event.Button) = .init(handleCursorButton),
    cursor_axis: wl.Listener(*wlr.Pointer.event.Axis) = .init(handleCursorAxis),
    cursor_frame: wl.Listener(*wlr.Cursor) = .init(handleCursorFrame),

    const Self = @This();

    pub fn init() !Self {
        const wl_server = try wl.Server.create();
        const loop = wl_server.getEventLoop();
        const backend = try wlr.Backend.autocreate(loop, null);
        const renderer = try wlr.Renderer.autocreate(backend);
        const output_layout = try wlr.OutputLayout.create(wl_server);
        const scene = try wlr.Scene.create();

        var server: Self = .{
            .wl_server = wl_server,
            .backend = backend,
            .renderer = renderer,
            .allocator = try wlr.Allocator.autocreate(backend, renderer),
            .scene = scene,
            .output_layout = output_layout,
            .scene_output_layout = try scene.attachOutputLayout(output_layout),
            .xdg_shell = try wlr.XdgShell.create(wl_server, 2),
            .seat = try wlr.Seat.create(wl_server, "default"),
            .cursor = try wlr.Cursor.create(),
            .cursor_mgr = try wlr.XcursorManager.create(null, 24),
        };

        try server.renderer.initServer(wl_server);

        _ = try wlr.Compositor.create(server.wl_server, 6, server.renderer);
        _ = try wlr.Subcompositor.create(server.wl_server);
        _ = try wlr.DataDeviceManager.create(server.wl_server);

        server.backend.events.new_output.add(&server.new_output);
        server.xdg_shell.events.new_toplevel.add(&server.new_xdg_toplevel);
        server.xdg_shell.events.new_popup.add(&server.new_xdg_popup);
        server.views.init();

        server.backend.events.new_input.add(&server.new_input);
        server.seat.events.request_set_cursor.add(&server.request_set_cursor);
        server.seat.events.request_set_selection.add(&server.request_set_selection);
        server.keyboards.init();

        server.cursor.attachOutputLayout(server.output_layout);
        try server.cursor_mgr.load(1);
        cursor.initCursorHandlers(&server);

        return server;
    }

    pub fn deinit(self: *Self) void {
        self.wl_server.destroyClients();

        self.new_input.link.remove();
        self.new_output.link.remove();
        self.new_xdg_toplevel.link.remove();
        self.new_xdg_popup.link.remove();
        self.request_set_cursor.link.remove();
        self.request_set_selection.link.remove();
        self.cursor_motion.link.remove();
        self.cursor_motion_absolute.link.remove();
        self.cursor_button.link.remove();
        self.cursor_axis.link.remove();
        self.cursor_frame.link.remove();

        self.backend.destroy();
        self.wl_server.destroy();
    }

    pub fn run(self: *Self) void {
        self.wl_server.run();
    }

    pub fn handleKeybind(self: *Self, key: xkb.Keysym) bool {
        switch (@intFromEnum(key)) {
            xkb.Keysym.Escape => {
                self.wl_server.terminate();
                return true;
            },
            xkb.Keysym.F1 => {
                if (self.views.length() < 2) return true;
                const next_view: *View = @fieldParentPtr("link", self.views.link.prev.?);
                next_view.focus();
                return true;
            },
            else => return false,
        }
    }

    fn handleNewOutput(listener: *wl.Listener(*wlr.Output), wlr_output: *wlr.Output) void {
        const self: *Self = @fieldParentPtr("new_output", listener);

        if (!wlr_output.initRender(self.allocator, self.renderer)) return;

        var state = wlr.Output.State.init();
        defer state.finish();

        state.setEnabled(true);
        if (wlr_output.preferredMode()) |mode| {
            state.setMode(mode);
        }
        if (!wlr_output.commitState(&state)) return;

        _ = Output.create(self, wlr_output) catch {
            std.log.err("failed to allocate new output", .{});
            wlr_output.destroy();
            return;
        };
    }

    fn handleNewXdgToplevel(listener: *wl.Listener(*wlr.XdgToplevel), xdg_toplevel: *wlr.XdgToplevel) void {
        const self: *Self = @fieldParentPtr("new_xdg_toplevel", listener);
        _ = View.create(self, xdg_toplevel) catch {
            std.log.err("failed to allocate new view", .{});
        };
    }

    fn handleNewXdgPopup(_: *wl.Listener(*wlr.XdgPopup), xdg_popup: *wlr.XdgPopup) void {
        const xdg_surface = xdg_popup.base;

        const parent = wlr.XdgSurface.tryFromWlrSurface(xdg_popup.parent.?) orelse return;
        const parent_tree = @as(?*wlr.SceneTree, @ptrCast(@alignCast(parent.data))) orelse return;

        const scene_tree = parent_tree.createSceneXdgSurface(xdg_surface) catch {
            std.log.err("failed to allocate xdg popup node", .{});
            return;
        };
        xdg_surface.data = scene_tree;

        const gpa = std.heap.c_allocator;
        const popup = gpa.create(Popup) catch {
            std.log.err("failed to allocate new popup", .{});
            return;
        };
        popup.* = .{
            .xdg_popup = xdg_popup,
        };

        xdg_surface.surface.events.commit.add(&popup.commit);
        xdg_popup.events.destroy.add(&popup.destroy);
    }

    fn handleNewInput(listener: *wl.Listener(*wlr.InputDevice), device: *wlr.InputDevice) void {
        const self: *Self = @fieldParentPtr("new_input", listener);
        switch (device.type) {
            .keyboard => _ = Keyboard.create(self, device) catch |err| {
                std.log.err("failed to create keyboard: {}", .{err});
                return;
            },
            .pointer => self.cursor.attachInputDevice(device),
            else => {},
        }

        self.seat.setCapabilities(.{
            .pointer = true,
            .keyboard = self.keyboards.length() > 0,
        });
    }

    fn handleRequestSetCursor(
        listener: *wl.Listener(*wlr.Seat.event.RequestSetCursor),
        event: *wlr.Seat.event.RequestSetCursor,
    ) void {
        const self: *Self = @fieldParentPtr("request_set_cursor", listener);
        if (event.seat_client == self.seat.pointer_state.focused_client)
            self.cursor.setSurface(event.surface, event.hotspot_x, event.hotspot_y);
    }

    fn handleRequestSetSelection(
        listener: *wl.Listener(*wlr.Seat.event.RequestSetSelection),
        event: *wlr.Seat.event.RequestSetSelection,
    ) void {
        const self: *Self = @fieldParentPtr("request_set_selection", listener);
        self.seat.setSelection(event.source, event.serial);
    }

    fn handleCursorMotion(listener: *wl.Listener(*wlr.Pointer.event.Motion), event: *wlr.Pointer.event.Motion) void {
        const self: *Self = @fieldParentPtr("cursor_motion", listener);
        cursor.handleCursorMotion(self, event.delta_x, event.delta_y, event.time_msec);
    }

    fn handleCursorMotionAbsolute(listener: *wl.Listener(*wlr.Pointer.event.MotionAbsolute), event: *wlr.Pointer.event.MotionAbsolute) void {
        const self: *Self = @fieldParentPtr("cursor_motion_absolute", listener);
        cursor.handleCursorMotionAbsolute(self, event.x, event.y, event.time_msec);
    }

    fn handleCursorButton(listener: *wl.Listener(*wlr.Pointer.event.Button), event: *wlr.Pointer.event.Button) void {
        const self: *Self = @fieldParentPtr("cursor_button", listener);
        cursor.handleCursorButton(self, event.time_msec, event.button, event.state);
    }

    fn handleCursorAxis(listener: *wl.Listener(*wlr.Pointer.event.Axis), event: *wlr.Pointer.event.Axis) void {
        const self: *Self = @fieldParentPtr("cursor_axis", listener);
        cursor.handleCursorAxis(self, event.time_msec, event.orientation, event.delta);
    }

    fn handleCursorFrame(listener: *wl.Listener(*wlr.Cursor), _: *wlr.Cursor) void {
        const self: *Self = @fieldParentPtr("cursor_frame", listener);
        cursor.handleCursorFrame(self);
    }
};

const Popup = struct {
    xdg_popup: *wlr.XdgPopup,

    commit: wl.Listener(*wlr.Surface) = .init(handleCommit),
    destroy: wl.Listener(void) = .init(handleDestroy),

    fn handleCommit(listener: *wl.Listener(*wlr.Surface), _: *wlr.Surface) void {
        const popup: *Popup = @fieldParentPtr("commit", listener);
        if (popup.xdg_popup.base.initial_commit) {
            _ = popup.xdg_popup.base.scheduleConfigure();
        }
    }

    fn handleDestroy(listener: *wl.Listener(void)) void {
        const popup: *Popup = @fieldParentPtr("destroy", listener);
        popup.commit.link.remove();
        popup.destroy.link.remove();

        const gpa = std.heap.c_allocator;
        gpa.destroy(popup);
    }
};
```

- [ ] **Step 2: 更新 main.zig**
将 main.zig 简化为入口点：

```zig
// src/main.zig
const std = @import("std");
const Server = @import("server.zig").Server;
const wlr = @import("wlroots");

pub fn main() anyerror!void {
    wlr.log.init(.debug, null);

    var server = try Server.init();
    defer server.deinit();

    var buf: [11]u8 = undefined;
    const socket = try server.wl_server.addSocketAuto(&buf);

    if (std.os.argv.len >= 2) {
        const cmd = std.mem.span(std.os.argv[1]);
        var child = std.process.Child.init(&[_][]const u8{ "/bin/sh", "-c", cmd }, std.heap.c_allocator);
        var env_map = try std.process.getEnvMap(std.heap.c_allocator);
        defer env_map.deinit();
        try env_map.put("WAYLAND_DISPLAY", socket);
        child.env_map = &env_map;
        try child.spawn();
    }

    try server.backend.start();

    std.log.info("Running compositor on WAYLAND_DISPLAY={s}", .{socket});
    server.run();
}
```

- [ ] **Step 3: 验证编译和运行**
Run: `zig build && ./zig-out/bin/wavo 2>&1 | head -5`
Expected: 编译成功，compositor 启动

- [ ] **Step 4: 提交**
```bash
git add src/server.zig src/main.zig
git commit -m "feat: create Server structure and simplify main.zig"
```

---

## Phase 2: EventBus 集成

### Task 6: 更新 EventBus 事件类型

**Files:**
- Modify: `src/event_bus.zig`

- [ ] **Step 1: 更新事件类型定义**
修改 `src/event_bus.zig`：

```zig
// src/event_bus.zig
const std = @import("std");

pub const EventType = enum(u32) {
    // === 生命周期 ===
    compositor_start = 1,
    compositor_stop = 2,

    // === 输出 ===
    output_add = 10,
    output_remove = 11,
    output_layout_change = 12,

    // === 窗口 ===
    view_add = 20,
    view_remove = 21,
    view_focus = 22,
    view_unfocus = 23,
    view_map = 24,
    view_unmap = 25,
    view_move = 26,
    view_resize = 27,

    // === 输入 ===
    key_press = 30,
    key_release = 31,
    button_press = 32,
    button_release = 33,
    pointer_motion = 34,

    // === 渲染 ===
    pre_render = 40,
    post_render = 41,

    // === 配置 ===
    config_reload = 50,
    keybind_trigger = 51,
};

pub const Modifiers = struct {
    shift: bool = false,
    caps: bool = false,
    ctrl: bool = false,
    alt: bool = false,
    mod2: bool = false,
    mod3: bool = false,
    super: bool = false,
    mod5: bool = false,
};

pub const Geometry = struct {
    x: i32,
    y: i32,
    width: u32,
    height: u32,
};

pub const KeyEvent = struct {
    keycode: u32,
    keysym: u32,
    modifiers: Modifiers,
    handled: bool = false,
};

pub const ViewEvent = struct {
    view: ?*anyopaque,
    old_geometry: ?Geometry,
    new_geometry: ?Geometry,
};

pub const ButtonEvent = struct {
    button: u32,
    state: enum { pressed, released },
    x: f64,
    y: f64,
};

pub const KeybindEvent = struct {
    command: []const u8,
    view: ?*anyopaque,
};

pub const Subscriber = struct {
    callback: *const fn (EventType, ?*anyopaque) void,
    context: ?*anyopaque,
};

pub const EventBus = struct {
    const Self = @This();

    subscribers: std.AutoHashMapUnmanaged(EventType, std.ArrayListUnmanaged(Subscriber)),
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) Self {
        return .{
            .subscribers = .{},
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *Self) void {
        var iter = self.subscribers.iterator();
        while (iter.next()) |entry| {
            entry.value_ptr.deinit(self.allocator);
        }
        self.subscribers.deinit(self.allocator);
    }

    pub fn subscribe(self: *Self, event_type: EventType, subscriber: Subscriber) !void {
        const gop = try self.subscribers.getOrPut(self.allocator, event_type);
        if (!gop.found_existing) {
            gop.value_ptr.* = .{};
        }
        try gop.value_ptr.append(self.allocator, subscriber);
    }

    pub fn unsubscribe(self: *Self, event_type: EventType, callback: *const fn (EventType, ?*anyopaque) void) void {
        if (self.subscribers.get(event_type)) |*list| {
            var i: usize = 0;
            while (i < list.items.len) {
                if (list.items[i].callback == callback) {
                    _ = list.swapRemove(i);
                } else {
                    i += 1;
                }
            }
        }
    }

    pub fn emit(self: *Self, event_type: EventType, data: ?*anyopaque) void {
        if (self.subscribers.get(event_type)) |list| {
            for (list.items) |subscriber| {
                subscriber.callback(event_type, data);
            }
        }
    }

    pub fn emitTyped(self: *Self, comptime event_type: EventType, data: anytype) void {
        self.emit(event_type, data);
    }
};
```

- [ ] **Step 2: 验证编译**
Run: `zig build 2>&1 | head -20`
Expected: 编译成功

- [ ] **Step 3: 提交**
```bash
git add src/event_bus.zig
git commit -m "feat: update EventBus with comprehensive event types"
```

---

### Task 7: 集成 EventBus 到 Server

**Files:**
- Modify: `src/server.zig`
- Modify: `src/view.zig`

- [ ] **Step 1: 添加 EventBus 到 Server**
在 `src/server.zig` 中添加 EventBus：

```zig
// 在 server.zig 顶部添加导入
const event_bus = @import("event_bus.zig");

// 在 Server 结构中添加
pub const Server = struct {
    // ... 现有字段 ...

    // === wavo 子系统 ===
    event_bus: event_bus.EventBus,

    // ... 其他字段 ...
};
```

在 `init()` 函数中初始化：
```zig
pub fn init() !Self {
    // ... 现有初始化代码 ...

    var server: Self = .{
        // ... 现有字段 ...
        .event_bus = event_bus.EventBus.init(std.heap.c_allocator),
        // ... 其他字段 ...
    };

    // ... 其余初始化代码 ...
}
```

在 `deinit()` 中清理：
```zig
pub fn deinit(self: *Self) void {
    // ... 现有清理代码 ...
    self.event_bus.deinit();
    // ... 其余清理 ...
}
```

- [ ] **Step 2: 在 View 事件处理中发送事件**
修改 `src/view.zig`，在 map/unmap 等处理中发送事件：

```zig
// 在 handleMap 中添加
fn handleMap(listener: *wl.Listener(void)) void {
    const view: *View = @fieldParentPtr("map", listener);
    view.server.views.prepend(view);

    // 发送事件
    const view_event = event_bus.ViewEvent{
        .view = view,
        .old_geometry = null,
        .new_geometry = .{ .x = view.x, .y = view.y, .width = 0, .height = 0 },
    };
    view.server.event_bus.emit(.view_map, &view_event);

    view.focus();
}

// 在 handleUnmap 中添加
fn handleUnmap(listener: *wl.Listener(void)) void {
    const view: *View = @fieldParentPtr("unmap", listener);

    // 发送事件
    const view_event = event_bus.ViewEvent{
        .view = view,
        .old_geometry = null,
        .new_geometry = null,
    };
    view.server.event_bus.emit(.view_unmap, &view_event);

    view.link.remove();
    if (view.server.focused_view == view) {
        view.server.focused_view = null;
    }
}
```

- [ ] **Step 3: 验证编译**
Run: `zig build 2>&1 | head -20`
Expected: 编译成功

- [ ] **Step 4: 提交**
```bash
git add src/server.zig src/view.zig
git commit -m "feat: integrate EventBus into Server and View"
```

---

## Phase 3: 配置系统整合

### Task 8: 更新配置结构

**Files:**
- Modify: `src/config.zig`
- Modify: `config/default.toml`

- [ ] **Step 1: 更新 config.zig**
添加新的配置结构：

```zig
// src/config.zig
const std = @import("std");

pub const CompositorConfig = struct {
    name: []const u8 = "wavo",
    version: []const u8 = "0.1.0",
};

pub const RenderingConfig = struct {
    backend: []const u8 = "auto",
    fps_limit: u32 = 120,
    vsync: bool = true,
};

pub const PluginsConfig = struct {
    auto_load: [][]const u8 = &[_][]const u8{ "tiling", "blur" },
    directories: [][]const u8 = &[_][]const u8{},
};

pub const TilingLayoutConfig = struct {
    gaps: i32 = 5,
    border_width: u32 = 2,
    focus_follows_mouse: bool = true,
    master_ratio: f32 = 0.55,
};

pub const StackingLayoutConfig = struct {
    gaps: i32 = 0,
};

pub const LayoutConfig = struct {
    default_layout: []const u8 = "tiling",
    tiling: TilingLayoutConfig = .{},
    stacking: StackingLayoutConfig = .{},
};

pub const VisualConfig = struct {
    blur_enabled: bool = true,
    blur_radius: u32 = 10,
    animations_enabled: bool = true,
    animation_duration_ms: u32 = 200,
};

pub const ThemeConfig = struct {
    background: []const u8 = "#1a1b26",
    foreground: []const u8 = "#c0caf5",
    accent: []const u8 = "#7aa2f7",
    border_focused: []const u8 = "#7aa2f7",
    border_unfocused: []const u8 = "#414868",
};

pub const OutputConfig = struct {
    scale: f32 = 1.0,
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

    const Self = @This();

    pub fn load(allocator: std.mem.Allocator, path: []const u8) !Self {
        // 简化版：使用默认配置，后续添加 TOML 解析
        _ = path;
        var config: Self = .{};
        try config.keybindings.put(allocator, "Super+Return", "exec kitty");
        try config.keybindings.put(allocator, "Super+q", "close");
        try config.keybindings.put(allocator, "Super+j", "focus-next");
        try config.keybindings.put(allocator, "Super+k", "focus-prev");
        try config.keybindings.put(allocator, "Super+f", "fullscreen");
        try config.keybindings.put(allocator, "Super+Escape", "exit");
        return config;
    }

    pub fn deinit(self: *Self, allocator: std.mem.Allocator) void {
        var kb_iter = self.keybindings.iterator();
        while (kb_iter.next()) |entry| {
            allocator.free(entry.key_ptr.*);
            allocator.free(entry.value_ptr.*);
        }
        self.keybindings.deinit(allocator);
    }
};
```

- [ ] **Step 2: 验证编译**
Run: `zig build 2>&1 | head -20`
Expected: 编译成功

- [ ] **Step 3: 提交**
```bash
git add src/config.zig
git commit -m "feat: update Config with new structure"
```

---

### Task 9: 集成 Keybindings

**Files:**
- Modify: `src/keybindings.zig`
- Modify: `src/server.zig`

- [ ] **Step 1: 更新 keybindings.zig**

```zig
// src/keybindings.zig
const std = @import("std");
const xkb = @import("xkbcommon");
const wlr = @import("wlroots");

const Config = @import("config.zig").Config;

pub const Keybindings = struct {
    bindings: std.StringHashMapUnmanaged([]const u8),
    modifiers: std.StringHashMapUnmanaged(u32),

    const Self = @This();

    pub fn init(allocator: std.mem.Allocator, config: Config) !Self {
        var self: Self = .{
            .bindings = .{},
            .modifiers = .{},
        };

        // 复制配置中的 keybindings
        var iter = config.keybindings.iterator();
        while (iter.next()) |entry| {
            try self.bindings.put(allocator, entry.key_ptr.*, entry.value_ptr.*);
        }

        // 设置修饰键映射
        try self.modifiers.put(allocator, "Super", xkb.Keysym.Super_L);
        try self.modifiers.put(allocator, "Shift", xkb.Keysym.Shift_L);
        try self.modifiers.put(allocator, "Ctrl", xkb.Keysym.Control_L);
        try self.modifiers.put(allocator, "Alt", xkb.Keysym.Alt_L);

        return self;
    }

    pub fn deinit(self: *Self, allocator: std.mem.Allocator) void {
        self.bindings.deinit(allocator);
        self.modifiers.deinit(allocator);
    }

    pub fn match(self: *Self, keycode: u32, modifiers: wlr.Keyboard.ModifierMask, keysym: xkb.Keysym) ?[]const u8 {
        _ = keycode;
        _ = modifiers;

        // 简化版：直接匹配 Super+Escape 和其他快捷键
        switch (@intFromEnum(keysym)) {
            xkb.Keysym.Escape => return "exit",
            xkb.Keysym.Return => return "exec kitty",
            xkb.Keysym.q => return "close",
            xkb.Keysym.j => return "focus-next",
            xkb.Keysym.k => return "focus-prev",
            xkb.Keysym.f => return "fullscreen",
            else => return null,
        }
    }
};
```

- [ ] **Step 2: 添加 Keybindings 到 Server**
在 server.zig 中：

```zig
// 导入
const keybindings = @import("keybindings.zig");
const config_mod = @import("config.zig");

// 在 Server 结构中
pub const Server = struct {
    // ... 现有字段 ...
    config: config_mod.Config,
    keybindings: keybindings.Keybindings,
    // ... 其他字段 ...
};

// 在 init() 中
pub fn init() !Self {
    const cfg = try config_mod.Config.init(std.heap.c_allocator, "config/default.toml");
    const kbs = try keybindings.Keybindings.init(std.heap.c_allocator, cfg);

    var server: Self = .{
        // ... 现有字段 ...
        .config = cfg,
        .keybindings = kbs,
        // ... 其他字段 ...
    };
    // ...
}

// 在 deinit() 中
pub fn deinit(self: *Self) void {
    self.keybindings.deinit(std.heap.c_allocator);
    self.config.deinit(std.heap.c_allocator);
    // ...
}
```

- [ ] **Step 3: 验证编译**
Run: `zig build 2>&1 | head -20`
Expected: 编译成功

- [ ] **Step 4: 提交**
```bash
git add src/keybindings.zig src/server.zig
git commit -m "feat: integrate Keybindings into Server"
```

---

## Phase 4: 插件系统更新

### Task 10: 更新插件头文件

**Files:**
- Modify: `include/wavo_plugin.h`

- [ ] **Step 1: 更新 wavo_plugin.h**
更新插件 API 头文件（见设计文档中的完整定义）

- [ ] **Step 2: 提交**
```bash
git add include/wavo_plugin.h
git commit -m "feat: update plugin API header to v2"
```

---

### Task 11: 更新 Plugin API 实现

**Files:**
- Modify: `src/plugin_api.zig`

- [ ] **Step 1: 实现导出的 C API 函数**

```zig
// src/plugin_api.zig
const std = @import("std");
const wl = @import("wayland").server.wl;
const wlr = @import("wlroots");
const event_bus = @import("event_bus.zig");
const Server = @import("server.zig").Server;
const View = @import("view.zig").View;

// 全局 server 引用
var global_server: ?*Server = null;

pub fn setServer(server: *Server) void {
    global_server = server;
}

// === View 操作 ===

export fn wavo_view_get_geometry(view: ?*anyopaque, out: *event_bus.Geometry) bool {
    const v = @as(?*View, @ptrCast(@alignCast(view))) orelse return false;
    out.* = .{
        .x = v.x,
        .y = v.y,
        .width = 0, // 从 xdg_toplevel 获取
        .height = 0,
    };
    const geo = v.xdg_toplevel.base.geometry;
    out.width = @intCast(geo.width);
    out.height = @intCast(geo.height);
    return true;
}

export fn wavo_view_set_geometry(view: ?*anyopaque, geo: *const event_bus.Geometry) bool {
    const v = @as(?*View, @ptrCast(@alignCast(view))) orelse return false;
    v.setGeometry(geo.x, geo.y, geo.width, geo.height);
    return true;
}

export fn wavo_view_get_title(view: ?*anyopaque, out: *[*:0]const u8) bool {
    const v = @as(?*View, @ptrCast(@alignCast(view))) orelse return false;
    if (v.xdg_toplevel.title) |title| {
        out.* = title;
        return true;
    }
    return false;
}

export fn wavo_view_get_app_id(view: ?*anyopaque, out: *[*:0]const u8) bool {
    const v = @as(?*View, @ptrCast(@alignCast(view))) orelse return false;
    if (v.xdg_toplevel.app_id) |app_id| {
        out.* = app_id;
        return true;
    }
    return false;
}

export fn wavo_view_is_focused(view: ?*anyopaque) bool {
    const v = @as(?*View, @ptrCast(@alignCast(view))) orelse return false;
    const server = global_server orelse return false;
    return server.focused_view == v;
}

export fn wavo_view_focus(view: ?*anyopaque) bool {
    const v = @as(?*View, @ptrCast(@alignCast(view))) orelse return false;
    v.focus();
    return true;
}

export fn wavo_view_close(view: ?*anyopaque) bool {
    const v = @as(?*View, @ptrCast(@alignCast(view))) orelse return false;
    v.close();
    return true;
}

// === 视图迭代 ===

export fn wavo_view_get_first() ?*anyopaque {
    const server = global_server orelse return null;
    if (server.views.first) |first| {
        return @as(*View, @fieldParentPtr("link", first));
    }
    return null;
}

export fn wavo_view_get_next(current: ?*anyopaque) ?*anyopaque {
    const v = @as(?*View, @ptrCast(@alignCast(current))) orelse return null;
    if (v.link.next) |next| {
        return @as(*View, @fieldParentPtr("link", next));
    }
    return null;
}

export fn wavo_view_get_focused() ?*anyopaque {
    const server = global_server orelse return null;
    return server.focused_view;
}

// === 事件订阅 ===

export fn wavo_subscribe_event(event_type: u32) void {
    // 通过 global_server.event_bus 订阅
    _ = event_type;
    // 实际实现在 plugin_manager.zig
}

export fn wavo_unsubscribe_event(event_type: u32) void {
    _ = event_type;
}

// === 配置 ===

export fn wavo_config_get_string(key: [*:0]const u8, out: *[*:0]const u8) bool {
    const server = global_server orelse return false;
    const key_slice = std.mem.span(key);

    // 简化版：直接返回硬编码值
    if (std.mem.eql(u8, key_slice, "theme.background")) {
        out.* = server.config.theme.background.ptr;
        return true;
    }
    return false;
}

export fn wavo_config_get_int(key: [*:0]const u8, out: *i32) bool {
    const server = global_server orelse return false;
    const key_slice = std.mem.span(key);

    if (std.mem.eql(u8, key_slice, "layout.tiling.gaps")) {
        out.* = server.config.layout.tiling.gaps;
        return true;
    }
    return false;
}

export fn wavo_config_get_bool(key: [*:0]const u8, out: *bool) bool {
    const server = global_server orelse return false;
    const key_slice = std.mem.span(key);

    if (std.mem.eql(u8, key_slice, "layout.tiling.focus_follows_mouse")) {
        out.* = server.config.layout.tiling.focus_follows_mouse;
        return true;
    }
    return false;
}
```

- [ ] **Step 2: 验证编译**
Run: `zig build 2>&1 | head -20`
Expected: 编译成功

- [ ] **Step 3: 提交**
```bash
git add src/plugin_api.zig
git commit -m "feat: implement exported C API functions"
```

---

### Task 12: 更新 Tiling 插件

**Files:**
- Modify: `plugins/tiling/plugin.zig`

- [ ] **Step 1: 更新 tiling 插件使用新 API**

```zig
// plugins/tiling/plugin.zig
const std = @import("std");
const wavo = @import("wavo_plugin");

const c = @cImport({
    @cInclude("wavo_plugin.h");
});

var server: ?*anyopaque = null;
var gaps: i32 = 5;
var master_ratio: f32 = 0.55;

export fn plugin_info() c.wavo_plugin_info {
    return .{
        .name = "tiling",
        .version = "0.1.0",
        .author = "wavo",
        .description = "Tiling layout plugin",
        .api_version = 2,
    };
}

export fn plugin_init(comp: ?*anyopaque) bool {
    server = comp;

    // 读取配置
    var gaps_val: i32 = 5;
    if (c.wavo_config_get_int("layout.tiling.gaps", &gaps_val)) {
        gaps = gaps_val;
    }

    var ratio_val: i32 = 55;
    if (c.wavo_config_get_int("layout.tiling.master_ratio", &ratio_val)) {
        master_ratio = @as(f32, @floatFromInt(ratio_val)) / 100.0;
    }

    // 订阅事件
    c.wavo_subscribe_event(24); // view_map

    return true;
}

export fn plugin_fini() void {
    server = null;
}

export fn plugin_handle_event(event_type: u32, data: ?*anyopaque) void {
    switch (event_type) {
        24 => { // view_map
            layoutAll();
        },
        21 => { // view_remove
            layoutAll();
        },
        else => {},
    }
    _ = data;
}

export fn plugin_layout_view(view: ?*anyopaque, suggested: ?*const c.wavo_geometry) bool {
    _ = suggested;
    layoutAll();
    return true;
}

fn layoutAll() void {
    if (server == null) return;

    // 获取所有视图
    var views: [32]?*anyopaque = undefined;
    var count: u32 = 0;

    var current = c.wavo_view_get_first();
    while (current != null and count < 32) {
        views[count] = current;
        current = c.wavo_view_get_next(current);
        count += 1;
    }

    if (count == 0) return;

    // 获取输出几何
    var output_geo: c.wavo_geometry = undefined;
    if (!c.wavo_get_output_geometry(0, &output_geo)) return;

    // 平铺布局算法
    const master_count = if (count > 1) @as(u32, 1) else count;
    const stack_count = count - master_count;

    const master_width = if (stack_count > 0)
        @as(u32, @intFromFloat(@as(f64, @floatFromInt(output_geo.width)) * master_ratio))
    else
        output_geo.width;

    // 布局主窗口
    if (master_count > 0) {
        const geo: c.wavo_geometry = .{
            .x = output_geo.x + gaps,
            .y = output_geo.y + gaps,
            .width = master_width - @as(i32, @intCast(gaps * 2)),
            .height = output_geo.height - @as(i32, @intCast(gaps * 2)),
        };
        _ = c.wavo_view_set_geometry(views[0], &geo);
    }

    // 布局堆叠窗口
    if (stack_count > 0) {
        const stack_width = output_geo.width - master_width;
        const stack_height = (output_geo.height - gaps * 2) / @as(i32, @intCast(stack_count));

        for (1..count) |i| {
            const geo: c.wavo_geometry = .{
                .x = output_geo.x + @as(i32, @intCast(master_width)) + gaps,
                .y = output_geo.y + @as(i32, @intCast(i - 1)) * stack_height + gaps,
                .width = stack_width - @as(i32, @intCast(gaps * 2)),
                .height = stack_height - @as(i32, @intCast(gaps * 2)),
            };
            _ = c.wavo_view_set_geometry(views[i], &geo);
        }
    }
}

export fn plugin_focus_next(current: ?*anyopaque) ?*anyopaque {
    if (current == null) {
        return c.wavo_view_get_first();
    }
    return c.wavo_view_get_next(current);
}

export fn plugin_focus_prev(current: ?*anyopaque) ?*anyopaque {
    _ = current;
    // 简化版：返回第一个视图
    return c.wavo_view_get_first();
}

// 导出接口
export fn wavo_plugin_get_interface() *const c.wavo_plugin_interface {
    const interface: c.wavo_plugin_interface = .{
        .info = plugin_info,
        .init = plugin_init,
        .fini = plugin_fini,
        .handle_event = plugin_handle_event,
        .config_update = null,
        .layout_view = plugin_layout_view,
        .focus_next = plugin_focus_next,
        .focus_prev = plugin_focus_prev,
    };
    return &interface;
}
```

- [ ] **Step 2: 验证编译**
Run: `zig build plugins 2>&1 | head -20`
Expected: 插件编译成功

- [ ] **Step 3: 提交**
```bash
git add plugins/tiling/plugin.zig
git commit -m "feat: update tiling plugin to use new API"
```

---

## Phase 5: 集成测试

### Task 13: 端到端测试

**Files:**
- 无新文件

- [ ] **Step 1: 构建所有组件**
Run: `zig build && zig build plugins`
Expected: compositor 和所有插件编译成功

- [ ] **Step 2: 运行 compositor**
Run: `./zig-out/bin/wavo &`
Expected: compositor 启动，监听 WAYLAND_DISPLAY

- [ ] **Step 3: 测试客户端连接**
Run: `WAYLAND_DISPLAY=wayland-0 kitty -e echo "test"`
Expected: 窗口显示

- [ ] **Step 4: 测试 keybindings**
Press: `Super+Escape`
Expected: compositor 退出

- [ ] **Step 5: 提交最终版本**
```bash
git add -A
git commit -m "feat: complete wavo integration - compositor with plugin system"
```

---

## 成功标准

1. ✅ compositor 编译并运行
2. ✅ 客户端可以连接并显示窗口
3. ✅ 基本事件系统工作
4. ✅ 插件系统可以加载和控制布局
5. ✅ keybindings 工作
