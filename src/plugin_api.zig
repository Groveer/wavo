const std = @import("std");
const compositor = @import("compositor.zig");
const window_manager = @import("window_manager.zig");
const output_manager = @import("output_manager.zig");

const RenderHook = struct {
    id: u64,
    output: *output_manager.Output,
    pre: ?*const fn (*anyopaque, *anyopaque) callconv(.c) void,
    post: ?*const fn (*anyopaque, *anyopaque) callconv(.c) void,
    userdata: ?*anyopaque,
};

var render_hooks: std.ArrayListUnmanaged(RenderHook) = .{};
var render_hooks_mutex: std.Thread.Mutex = .{};
var next_hook_id: u64 = 1;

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
