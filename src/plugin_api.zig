const std = @import("std");
const compositor = @import("compositor.zig");
const window_manager = @import("window_manager.zig");
const output_manager = @import("output_manager.zig");
const types = @import("types.zig");

const c = @cImport({
    @cInclude("wavo_plugin.h");
});

const RenderHook = struct {
    id: u64,
    output: *output_manager.Output,
    pre: ?*const fn (*anyopaque, *anyopaque) callconv(.c) void,
    post: ?*const fn (*anyopaque, *anyopaque) callconv(.c) void,
    userdata: ?*anyopaque,
};

var global_server: ?*compositor.Compositor = null;
var render_hooks: std.ArrayListUnmanaged(RenderHook) = .{};
var render_hooks_mutex: std.Thread.Mutex = .{};
var next_hook_id: u64 = 1;

pub fn setServer(server: *compositor.Compositor) void {
    global_server = server;
}

export fn wavo_subscribe_event(
    comp: ?*anyopaque,
    event_type: u32,
    callback: ?*const fn (?*anyopaque, u32, ?*anyopaque) callconv(.c) void,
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

export fn wavo_view_get_geometry_struct(view: ?*anyopaque, out: *c.wavo_geometry) void {
    const v: *window_manager.View = @ptrCast(@alignCast(view orelse return));
    out.* = .{
        .position = .{
            .x = v.geometry.x,
            .y = v.geometry.y,
        },
        .size = .{
            .width = v.geometry.width,
            .height = v.geometry.height,
        },
    };
}

export fn wavo_view_set_geometry_struct(view: ?*anyopaque, geometry: *const c.wavo_geometry) void {
    const v: *window_manager.View = @ptrCast(@alignCast(view orelse return));
    window_manager.ViewManager.setGeometry(v, .{
        .x = geometry.position.x,
        .y = geometry.position.y,
        .width = geometry.size.width,
        .height = geometry.size.height,
    });
}

export fn wavo_view_get_title(view: ?*anyopaque) ?[*:0]const u8 {
    const v: *window_manager.View = @ptrCast(@alignCast(view orelse return null));
    // TODO: Implement actual title retrieval
    _ = v;
    return null;
}

export fn wavo_view_get_app_id(view: ?*anyopaque) ?[*:0]const u8 {
    const v: *window_manager.View = @ptrCast(@alignCast(view orelse return null));
    // TODO: Implement actual app_id retrieval
    _ = v;
    return null;
}

export fn wavo_view_is_focused(view: ?*anyopaque) bool {
    const v: *window_manager.View = @ptrCast(@alignCast(view orelse return false));
    return v.focused;
}

export fn wavo_view_focus(view_ptr: ?*anyopaque) void {
    const view: *window_manager.View = @ptrCast(@alignCast(view_ptr orelse return));
    // TODO: Implement actual focus logic
    _ = view;
}

export fn wavo_view_close(view_ptr: ?*anyopaque) void {
    const view: *window_manager.View = @ptrCast(@alignCast(view_ptr orelse return));
    // TODO: Implement actual close logic
    _ = view;
}

export fn wavo_view_set_fullscreen(view: ?*anyopaque, fullscreen: bool) void {
    const v: *window_manager.View = @ptrCast(@alignCast(view orelse return));
    // TODO: Implement fullscreen logic
    _ = v;
    _ = fullscreen;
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

// View iteration
export fn wavo_view_get_first(comp: ?*anyopaque) ?*anyopaque {
    const compositor_ptr: *compositor.Compositor = @ptrCast(@alignCast(comp orelse return null));
    const views = compositor_ptr.view_manager.getViews();
    if (views.len == 0) return null;
    return @ptrCast(views[0]);
}

export fn wavo_view_get_next(current: ?*anyopaque) ?*anyopaque {
    const current_view: *window_manager.View = @ptrCast(@alignCast(current orelse return null));
    const comp = global_server orelse return null;
    const views = comp.view_manager.getViews();

    for (views, 0..) |view, i| {
        if (view == current_view and i + 1 < views.len) {
            return @ptrCast(views[i + 1]);
        }
    }
    return null;
}

export fn wavo_view_get_focused(comp: ?*anyopaque) ?*anyopaque {
    return wavo_get_focused_view(comp);
}

export fn wavo_get_outputs(comp: ?*anyopaque, count: ?*usize) ?[*]?*anyopaque {
    const compositor_ptr: *compositor.Compositor = @ptrCast(@alignCast(comp orelse return null));

    const outputs = compositor_ptr.output_manager_ptr.getOutputs();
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
    const output = compositor_ptr.output_manager_ptr.getFocusedOutput();
    return if (output) |o| @ptrCast(o) else null;
}

export fn wavo_output_get_id(output_ptr: ?*anyopaque) u64 {
    const output: *output_manager.Output = @ptrCast(@alignCast(output_ptr orelse return 0));
    return output.id;
}

// Output iteration and info
export fn wavo_get_output_count(comp: ?*anyopaque) usize {
    const compositor_ptr: *compositor.Compositor = @ptrCast(@alignCast(comp orelse return 0));
    const outputs = compositor_ptr.output_manager_ptr.getOutputs();
    return outputs.len;
}

export fn wavo_get_output_geometry(output_ptr: ?*anyopaque, geometry: *c.wavo_geometry) void {
    const output: *output_manager.Output = @ptrCast(@alignCast(output_ptr orelse return));
    geometry.* = .{
        .position = .{
            .x = output.x,
            .y = output.y,
        },
        .size = .{
            .width = output.width,
            .height = output.height,
        },
    };
}

export fn wavo_get_output_name(output_ptr: ?*anyopaque) ?[*:0]const u8 {
    const output: *output_manager.Output = @ptrCast(@alignCast(output_ptr orelse return null));
    // TODO: Implement actual output name retrieval
    _ = output;
    return null;
}

export fn wavo_register_render_hook(
    comp: ?*anyopaque,
    output_ptr: ?*anyopaque,
    pre: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) void,
    post: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) void,
    userdata: ?*anyopaque,
) u64 {
    const compositor_ptr: *compositor.Compositor = @ptrCast(@alignCast(comp orelse return 0));
    const output: *output_manager.Output = @ptrCast(@alignCast(output_ptr orelse return 0));

    render_hooks_mutex.lock();
    defer render_hooks_mutex.unlock();

    const id = next_hook_id;
    next_hook_id += 1;

    render_hooks.append(compositor_ptr.allocator, .{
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
    render_hooks_mutex.lock();
    defer render_hooks_mutex.unlock();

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

// Configuration access
export fn wavo_config_get_string(key: ?[*:0]const u8, default_value: ?[*:0]const u8) ?[*:0]const u8 {
    // TODO: Implement actual config string retrieval
    _ = key;
    return default_value;
}

export fn wavo_config_get_int(key: ?[*:0]const u8, default_value: i32) i32 {
    // TODO: Implement actual config int retrieval
    _ = key;
    return default_value;
}

export fn wavo_config_get_bool(key: ?[*:0]const u8, default_value: bool) bool {
    // TODO: Implement actual config bool retrieval
    _ = key;
    return default_value;
}

pub fn executeRenderHooks(output: *output_manager.Output, phase: enum { pre, post }) void {
    render_hooks_mutex.lock();
    defer render_hooks_mutex.unlock();

    for (render_hooks.items) |hook| {
        if (hook.output == output) {
            switch (phase) {
                .pre => if (hook.pre) |pre| pre(null, hook.output),
                .post => if (hook.post) |post| post(null, hook.output),
            }
        }
    }
}
