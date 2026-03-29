const std = @import("std");
const types = @import("../types.zig");

pub const RenderBackend = enum {
    opengl,
    vulkan,
    software,
};

const vtable = struct {
    begin_frame: *const fn (*Renderer, *Output) anyerror!void,
    end_frame: *const fn (*Renderer, *Output) anyerror!void,
    clear: *const fn (*Renderer, [4]f32) void,
    draw_texture: *const fn (*Renderer, *Texture, types.Geometry) void,
    draw_rect: *const fn (*Renderer, types.Geometry, [4]f32) void,
};

pub const Renderer = struct {
    backend: RenderBackend,
    allocator: std.mem.Allocator,
    impl: *const vtable,

    pub fn beginFrame(self: *Renderer, output: *Output) !void {
        return self.impl.begin_frame(self, output);
    }

    pub fn endFrame(self: *Renderer, output: *Output) !void {
        return self.impl.end_frame(self, output);
    }

    pub fn clear(self: *Renderer, color: [4]f32) void {
        self.impl.clear(self, color);
    }

    pub fn drawTexture(self: *Renderer, texture: *Texture, bounds: types.Geometry) void {
        self.impl.draw_texture(self, texture, bounds);
    }

    pub fn drawRect(self: *Renderer, bounds: types.Geometry, color: [4]f32) void {
        self.impl.draw_rect(self, bounds, color);
    }
};

pub const Texture = opaque {};
pub const Output = opaque {};
pub const Shader = opaque {};
