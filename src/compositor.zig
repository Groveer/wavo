const std = @import("std");
const event_bus = @import("event_bus.zig");
const window_manager = @import("window_manager.zig");
const output_manager = @import("output_manager.zig");
const input_handler = @import("input_handler.zig");
const renderer = @import("render/renderer.zig");

// Placeholder types - wlroots integration requires additional setup
// See: https://github.com/swaywm/zig-wlroots for integration examples
pub const WlrDisplay = opaque {};
pub const WlrBackend = opaque {};
pub const WlrCompositor = opaque {};
pub const WlrXdgShell = opaque {};
pub const WlrSeat = opaque {};

pub const Compositor = struct {
    allocator: std.mem.Allocator,

    display: ?*WlrDisplay,
    backend: ?*WlrBackend,
    renderer_ptr: ?*renderer.Renderer,
    wlr_compositor: ?*WlrCompositor,
    xdg_shell: ?*WlrXdgShell,
    seat: ?*WlrSeat,

    event_bus: event_bus.EventBus,
    view_manager: window_manager.ViewManager,
    output_manager_ptr: output_manager.OutputManager,
    input_handler_ptr: input_handler.InputHandler,

    running: bool,

    pub fn init(allocator: std.mem.Allocator) !Compositor {
        return .{
            .allocator = allocator,
            .display = null,
            .backend = null,
            .renderer_ptr = null,
            .wlr_compositor = null,
            .xdg_shell = null,
            .seat = null,
            .event_bus = event_bus.EventBus.init(allocator),
            .view_manager = window_manager.ViewManager.init(allocator),
            .output_manager_ptr = output_manager.OutputManager.init(allocator),
            .input_handler_ptr = input_handler.InputHandler.init(allocator),
            .running = false,
        };
    }

    pub fn deinit(self: *Compositor) void {
        self.input_handler_ptr.deinit();
        self.output_manager_ptr.deinit();
        self.view_manager.deinit();
        self.event_bus.deinit();
    }

    pub fn run(self: *Compositor) !void {
        self.running = true;

        // Emit compositor start event
        self.event_bus.emitTyped(.compositor_start, .compositor_start);

        std.debug.print("Wavo compositor framework initialized.\n", .{});
        std.debug.print("\\nNote: This is a framework skeleton. Full wlroots integration needed.\n", .{});
        std.debug.print("See docs/superpowers/specs/ for design documentation.\n", .{});
        std.debug.print("\\nPress Ctrl+C to exit.\\n", .{});

        // Main loop placeholder
        // TODO: Integrate with zig-wlroots 0.20 for real Wayland compositor
        // The zig-wlroots 0.20 API requires additional wayland module setup
        while (self.running) {
            std.Thread.sleep(1000000000);
        }
    }

    pub fn stop(self: *Compositor) void {
        self.running = false;
        self.event_bus.emitTyped(.compositor_stop, .compositor_stop);
    }

    pub fn getEventBus(self: *Compositor) *event_bus.EventBus {
        return &self.event_bus;
    }

    pub fn getViewManager(self: *Compositor) *window_manager.ViewManager {
        return &self.view_manager;
    }

    pub fn getOutputManager(self: *Compositor) *output_manager.OutputManager {
        return &self.output_manager_ptr;
    }

    pub fn getInputHandler(self: *Compositor) *input_handler.InputHandler {
        return &self.input_handler_ptr;
    }
};
