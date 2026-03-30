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
var compositor: ?*c.wavo_compositor = null;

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

fn pluginInfo() callconv(.c) c.wavo_plugin_info {
    return .{
        .name = "tiling",
        .version = "0.1.0",
        .author = "wavo",
        .description = "Tiling window layout with horizontal/vertical split",
        .api_version = c.WAVO_API_VERSION,
    };
}

fn pluginInit(comp: ?*c.wavo_compositor) callconv(.c) bool {
    compositor = comp;
    return true;
}

fn pluginFini() callconv(.c) void {}

fn handleEvent(comp: ?*c.wavo_compositor, event_type: u32, data: ?*anyopaque) callconv(.c) void {
    _ = data;

    switch (event_type) {
        0x0102, 0x0103 => arrangeViews(comp),
        else => {},
    }
}

fn configUpdate(key: [*c]const u8, value: [*c]const u8) callconv(.c) void {
    const key_str = std.mem.sliceTo(key, 0);
    const value_str = std.mem.sliceTo(value, 0);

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
