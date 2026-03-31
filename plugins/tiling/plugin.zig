const std = @import("std");

const c = @cImport({
    @cInclude("wavo_plugin.h");
});

const TilingConfig = struct {
    gaps: i32 = 5,
    master_ratio: f32 = 0.55,
    layout: Layout = .horizontal,

    const Layout = enum {
        horizontal,
        vertical,
    };
};

var config: TilingConfig = .{};
var compositor: ?*c.wavo_compositor = null;
var event_subscription_id: u64 = 0;

export fn wavo_plugin_get_interface() *const c.wavo_plugin_interface {
    return &interface;
}

const interface = c.wavo_plugin_interface{
    .info = pluginInfo,
    .init = pluginInit,
    .fini = pluginFini,
    .handle_event = handleEvent,
    .config_update = configUpdate,
    .layout_view = pluginLayoutView,
    .focus_next = focusNext,
    .focus_prev = focusPrev,
};

fn pluginInfo() callconv(.c) c.wavo_plugin_info {
    return .{
        .name = "tiling",
        .version = "0.1.0",
        .author = "wavo",
        .description = "Tiling window layout with horizontal/vertical split",
        .api_version = c.WAVO_API_VERSION,
    };
}

fn pluginInit() callconv(.c) bool {
    // 读取配置
    config.gaps = c.wavo_config_get_int("layout.tiling.gaps", 5);
    config.master_ratio = @as(f32, @floatFromInt(c.wavo_config_get_int("layout.tiling.master_ratio", 55))) / 100.0;

    return true;
}

fn pluginFini() callconv(.c) void {
    if (event_subscription_id != 0) {
        c.wavo_unsubscribe_event_simple(event_subscription_id);
    }
}

fn handleEvent(event_type: u32, data: ?*anyopaque) callconv(.c) void {
    _ = data;

    switch (event_type) {
        24, 21 => arrangeViews(compositor), // view_map, view_remove
        else => {},
    }
}

fn configUpdate(key: [*c]const u8, value: [*c]const u8) callconv(.c) void {
    const key_str = std.mem.sliceTo(key, 0);
    const value_str = std.mem.sliceTo(value, 0);

    if (std.mem.eql(u8, key_str, "layout.tiling.gaps")) {
        config.gaps = std.fmt.parseInt(i32, value_str, 10) catch 5;
    } else if (std.mem.eql(u8, key_str, "layout.tiling.master_ratio")) {
        const ratio = std.fmt.parseInt(i32, value_str, 10) catch 55;
        config.master_ratio = @as(f32, @floatFromInt(ratio)) / 100.0;
    } else if (std.mem.eql(u8, key_str, "layout.tiling.layout")) {
        if (std.mem.eql(u8, value_str, "vertical")) {
            config.layout = .vertical;
        } else {
            config.layout = .horizontal;
        }
    }
}

fn pluginLayoutView(view: ?*c.wavo_view, suggested: ?*const c.wavo_geometry) callconv(.c) bool {
    _ = view;
    _ = suggested;
    arrangeViews(compositor);
    return true;
}

fn focusNext(current: ?*c.wavo_view) callconv(.c) ?*c.wavo_view {
    if (current == null) {
        return c.wavo_view_get_first(compositor);
    }

    var next = c.wavo_view_get_next(current);
    if (next == null) {
        // 循环到第一个
        next = c.wavo_view_get_first(compositor);
    }

    if (next) |view| {
        c.wavo_view_focus(view);
    }
    return next;
}

fn focusPrev(current: ?*c.wavo_view) callconv(.c) ?*c.wavo_view {
    if (current == null) {
        // 获取最后一个
        var last: ?*c.wavo_view = null;
        var view = c.wavo_view_get_first(compositor);
        while (view != null) {
            last = view;
            view = c.wavo_view_get_next(view);
        }
        if (last) |v| {
            c.wavo_view_focus(v);
        }
        return last;
    }

    // 找到前一个视图
    var prev: ?*c.wavo_view = null;
    var view = c.wavo_view_get_first(compositor);
    while (view != null) {
        if (c.wavo_view_get_next(view) == current) {
            prev = view;
            break;
        }
        view = c.wavo_view_get_next(view);
    }

    if (prev == null) {
        // 循环到最后一个
        var last: ?*c.wavo_view = null;
        view = c.wavo_view_get_first(compositor);
        while (view != null) {
            last = view;
            view = c.wavo_view_get_next(view);
        }
        prev = last;
    }

    if (prev) |v| {
        c.wavo_view_focus(v);
    }
    return prev;
}

fn arrangeViews(comp: ?*c.wavo_compositor) void {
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
            const master_width = @as(i32, @intFromFloat(@as(f32, @floatFromInt(usable_width)) * config.master_ratio));
            const stack_width = usable_width - master_width - config.gaps;
            const stack_count = count - 1;
            const stack_height = @divTrunc(usable_height - config.gaps * @as(i32, @intCast(stack_count - 1)), @as(i32, @intCast(stack_count)));

            // 主窗口
            c.wavo_view_set_geometry(
                views.?[0],
                config.gaps,
                config.gaps,
                master_width,
                usable_height,
            );

            // 堆叠窗口
            for (1..count) |i| {
                const y = config.gaps + @as(i32, @intCast(i - 1)) * (stack_height + config.gaps);
                c.wavo_view_set_geometry(
                    views.?[i],
                    config.gaps + master_width + config.gaps,
                    y,
                    stack_width,
                    stack_height,
                );
            }
        },
        .vertical => {
            const master_height = @as(i32, @intFromFloat(@as(f32, @floatFromInt(usable_height)) * config.master_ratio));
            const stack_height = usable_height - master_height - config.gaps;
            const stack_count = count - 1;
            const stack_width = @divTrunc(usable_width - config.gaps * @as(i32, @intCast(stack_count - 1)), @as(i32, @intCast(stack_count)));

            // 主窗口
            c.wavo_view_set_geometry(
                views.?[0],
                config.gaps,
                config.gaps,
                usable_width,
                master_height,
            );

            // 堆叠窗口
            for (1..count) |i| {
                const x = config.gaps + @as(i32, @intCast(i - 1)) * (stack_width + config.gaps);
                c.wavo_view_set_geometry(
                    views.?[i],
                    x,
                    config.gaps + master_height + config.gaps,
                    stack_width,
                    stack_height,
                );
            }
        },
    }
}
