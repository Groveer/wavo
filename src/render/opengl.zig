const std = @import("std");
const renderer = @import("renderer.zig");
const types = @import("../types.zig");

const c = @cImport({
    @cInclude("GLES3/gl3.h");
});

pub const OpenGLRenderer = struct {
    base: renderer.Renderer,
    current_output: ?*renderer.Output,

    pub fn init(allocator: std.mem.Allocator) !*OpenGLRenderer {
        const self = try allocator.create(OpenGLRenderer);
        self.* = .{
            .base = .{
                .backend = .opengl,
                .allocator = allocator,
                .impl = &.{
                    .begin_frame = beginFrame,
                    .end_frame = endFrame,
                    .clear = clear,
                    .draw_texture = drawTexture,
                    .draw_rect = drawRect,
                },
            },
            .current_output = null,
        };
        return self;
    }

    pub fn deinit(self: *OpenGLRenderer) void {
        self.base.allocator.destroy(self);
    }

    fn beginFrame(base: *renderer.Renderer, output: *renderer.Output) anyerror!void {
        const self: *OpenGLRenderer = @alignCast(@fieldParentPtr("base", base));
        self.current_output = output;

        c.glClearColor(0.1, 0.1, 0.15, 1.0);
        c.glClear(c.GL_COLOR_BUFFER_BIT);
    }

    fn endFrame(base: *renderer.Renderer, output: *renderer.Output) anyerror!void {
        _ = output;
        const self: *OpenGLRenderer = @alignCast(@fieldParentPtr("base", base));
        self.current_output = null;
    }

    fn clear(base: *renderer.Renderer, color: [4]f32) void {
        _ = base;
        c.glClearColor(color[0], color[1], color[2], color[3]);
        c.glClear(c.GL_COLOR_BUFFER_BIT);
    }

    fn drawTexture(base: *renderer.Renderer, texture: *renderer.Texture, bounds: types.Geometry) void {
        _ = base;
        _ = texture;
        _ = bounds;
    }

    fn drawRect(base: *renderer.Renderer, bounds: types.Geometry, color: [4]f32) void {
        _ = base;
        _ = bounds;
        _ = color;
    }
};
