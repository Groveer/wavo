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
var compositor: ?*c.wavo_compositor = null;
var animations: std.ArrayListUnmanaged(Animation) = .{};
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

fn pluginInfo() callconv(.c) c.wavo_plugin_info {
    return .{
        .name = "animations",
        .version = "0.1.0",
        .author = "wavo",
        .description = "Window open/close/move animations",
        .api_version = c.WAVO_API_VERSION,
    };
}

fn pluginInit(comp: ?*c.wavo_compositor) callconv(.c) bool {
    compositor = comp;
    allocator = std.heap.c_allocator;
    return true;
}

fn pluginFini() callconv(.c) void {
    animations.deinit(allocator);
}

fn handleEvent(comp: ?*c.wavo_compositor, event_type: u32, data: ?*anyopaque) callconv(.c) void {
    _ = comp;

    switch (event_type) {
        0x0102 => {
            _ = data;
            // view_map - start open animation
        },
        0x0103 => {
            _ = data;
            // view_unmap - start close animation
        },
        0x0202 => {
            updateAnimations();
        },
        else => {},
    }
}

fn configUpdate(key: [*c]const u8, value: [*c]const u8) callconv(.c) void {
    const key_str = std.mem.sliceTo(key, 0);
    const value_str = std.mem.sliceTo(value, 0);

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
        const anim = animations.items[i];
        const elapsed = now - anim.start_time;

        if (elapsed >= anim.duration) {
            // Animation complete, apply final position
            _ = animations.swapRemove(i);
        } else {
            // Calculate current progress
            const progress = @as(f32, @floatFromInt(elapsed)) / @as(f32, @floatFromInt(anim.duration));
            const eased = applyEasing(progress);

            // Interpolate current position
            _ = lerp(anim.start_x, anim.end_x, eased);
            _ = lerp(anim.start_y, anim.end_y, eased);
            _ = lerp(anim.start_width, anim.end_width, eased);
            _ = lerp(anim.start_height, anim.end_height, eased);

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
