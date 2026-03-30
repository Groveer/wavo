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
var compositor: ?*c.wavo_compositor = null;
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

fn pluginInfo() callconv(.c) c.wavo_plugin_info {
    return .{
        .name = "stacking",
        .version = "0.1.0",
        .author = "wavo",
        .description = "Stacking (floating) window layout",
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
        0x0102 => onViewMap(comp),
        0x0103 => {},
        0x0106 => {},
        else => {},
    }
}

fn onViewMap(comp: ?*c.wavo_compositor) void {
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

    const offset_x: i32 = @as(i32, @intCast((count - 1) % 10)) * 30;
    const offset_y: i32 = @as(i32, @intCast((count - 1) % 10)) * 30;

    c.wavo_view_set_geometry(
        new_view,
        100 + offset_x,
        100 + offset_y,
        view_width,
        view_height,
    );

    c.wavo_view_focus(new_view);
    focused_index = count - 1;
}

fn configUpdate(key: [*c]const u8, value: [*c]const u8) callconv(.c) void {
    const key_str = std.mem.sliceTo(key, 0);
    const value_str = std.mem.sliceTo(value, 0);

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
