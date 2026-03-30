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
var compositor: ?*c.wavo_compositor = null;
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

fn pluginInfo() callconv(.c) c.wavo_plugin_info {
    return .{
        .name = "blur",
        .version = "0.1.0",
        .author = "wavo",
        .description = "Blur effect for window backgrounds",
        .api_version = c.WAVO_API_VERSION,
    };
}

fn pluginInit(comp: ?*c.wavo_compositor) callconv(.c) bool {
    compositor = comp;

    var out_count: usize = 0;
    const outputs = c.wavo_get_outputs(comp, &out_count);
    if (outputs != null and out_count > 0) {
        render_hook_id = c.wavo_register_render_hook(
            comp,
            outputs.?[0],
            preRender,
            postRender,
            null,
        );
        c.wavo_outputs_free(outputs);
    }

    return true;
}

fn pluginFini() callconv(.c) void {
    if (render_hook_id != 0) {
        c.wavo_unregister_render_hook(compositor, render_hook_id);
    }
}

fn preRender(comp: ?*c.wavo_compositor, output: ?*c.wavo_output, userdata: ?*anyopaque) callconv(.c) void {
    _ = comp;
    _ = output;
    _ = userdata;

    if (!config.enabled) return;
    // Placeholder: actual blur implementation requires OpenGL shaders
}

fn postRender(comp: ?*c.wavo_compositor, output: ?*c.wavo_output, userdata: ?*anyopaque) callconv(.c) void {
    _ = comp;
    _ = output;
    _ = userdata;
}

fn configUpdate(key: [*c]const u8, value: [*c]const u8) callconv(.c) void {
    const key_str = std.mem.sliceTo(key, 0);
    const value_str = std.mem.sliceTo(value, 0);

    if (std.mem.eql(u8, key_str, "radius")) {
        config.radius = std.fmt.parseInt(i32, value_str, 10) catch 10;
    } else if (std.mem.eql(u8, key_str, "strength")) {
        config.strength = std.fmt.parseFloat(f32, value_str) catch 0.5;
    } else if (std.mem.eql(u8, key_str, "enabled")) {
        config.enabled = std.mem.eql(u8, value_str, "true");
    }
}
