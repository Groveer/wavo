const std = @import("std");
const types = @import("types.zig");
const renderer = @import("render/renderer.zig");

// Placeholder types - will be replaced with actual wlroots types when integrated
pub const WlrOutput = opaque {};
pub const WlrOutputTransform = enum {
    normal,
    @"90",
    @"180",
    @"270",
    flipped,
    flipped_90,
    flipped_180,
    flipped_270,
};

pub const Output = struct {
    id: u64,
    wlr_output: ?*WlrOutput,

    x: i32,
    y: i32,
    width: i32,
    height: i32,
    scale: f64,
    transform: WlrOutputTransform,

    active_workspace: u8,
    renderer_ptr: ?*renderer.Renderer,
};

pub const OutputManager = struct {
    const Allocator = std.mem.Allocator;

    outputs: std.ArrayListUnmanaged(*Output) = .{},
    focused_output: ?*Output,
    next_id: u64 = 1,
    allocator: Allocator,

    pub fn init(allocator: Allocator) OutputManager {
        return .{
            .outputs = .{},
            .focused_output = null,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *OutputManager) void {
        for (self.outputs.items) |output| {
            self.allocator.destroy(output);
        }
        self.outputs.deinit(self.allocator);
    }

    pub fn createOutput(self: *OutputManager, wlr_output: ?*WlrOutput, width: i32, height: i32) !*Output {
        const output = try self.allocator.create(Output);
        output.* = .{
            .id = self.next_id,
            .wlr_output = wlr_output,
            .x = 0,
            .y = 0,
            .width = width,
            .height = height,
            .scale = 1.0,
            .transform = .normal,
            .active_workspace = 0,
            .renderer_ptr = null,
        };
        self.next_id += 1;
        try self.outputs.append(self.allocator, output);

        if (self.focused_output == null) {
            self.focused_output = output;
        }

        return output;
    }

    pub fn destroyOutput(self: *OutputManager, output: *Output) void {
        for (self.outputs.items, 0..) |o, i| {
            if (o == output) {
                _ = self.outputs.swapRemove(i);
                if (self.focused_output == output) {
                    self.focused_output = if (self.outputs.items.len > 0)
                        self.outputs.items[0]
                    else
                        null;
                }
                self.allocator.destroy(output);
                return;
            }
        }
    }

    pub fn getOutputs(self: *OutputManager) []*Output {
        return self.outputs.items;
    }

    pub fn getFocusedOutput(self: *OutputManager) ?*Output {
        return self.focused_output;
    }

    pub fn getSize(output: *Output) struct { width: i32, height: i32 } {
        return .{
            .width = output.width,
            .height = output.height,
        };
    }
};
