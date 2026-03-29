const std = @import("std");
const event_bus = @import("event_bus.zig");
const types = @import("types.zig");

// Placeholder for wlr.XdgSurface - will be replaced with actual type when integrated
pub const XdgSurface = opaque {};

pub const View = struct {
    id: u64,
    xdg_surface: ?*XdgSurface,
    output: ?*Output,

    geometry: types.Geometry,
    pending_geometry: ?types.Geometry,

    mapped: bool,
    focused: bool,
    fullscreen: bool,
    floating: bool,

    tags: u32,
    workspace: u8,
};

pub const ViewManager = struct {
    const Allocator = std.mem.Allocator;

    views: std.ArrayListUnmanaged(*View) = .{},
    focused_view: ?*View,
    next_id: u64 = 1,
    allocator: Allocator,

    pub fn init(allocator: Allocator) ViewManager {
        return .{
            .views = .{},
            .focused_view = null,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *ViewManager) void {
        for (self.views.items) |view| {
            self.allocator.destroy(view);
        }
        self.views.deinit(self.allocator);
    }

    pub fn createView(self: *ViewManager, xdg_surface: ?*XdgSurface) !*View {
        const view = try self.allocator.create(View);
        view.* = .{
            .id = self.next_id,
            .xdg_surface = xdg_surface,
            .output = null,
            .geometry = .{ .x = 0, .y = 0, .width = 800, .height = 600 },
            .pending_geometry = null,
            .mapped = false,
            .focused = false,
            .fullscreen = false,
            .floating = false,
            .tags = 1,
            .workspace = 0,
        };
        self.next_id += 1;
        try self.views.append(self.allocator, view);
        return view;
    }

    pub fn destroyView(self: *ViewManager, view: *View) void {
        for (self.views.items, 0..) |v, i| {
            if (v == view) {
                _ = self.views.swapRemove(i);
                self.allocator.destroy(view);
                return;
            }
        }
    }

    pub fn getViews(self: *ViewManager) []*View {
        return self.views.items;
    }

    pub fn focusView(self: *ViewManager, view: ?*View) void {
        if (self.focused_view) |old_focused| {
            old_focused.focused = false;
        }
        self.focused_view = view;
        if (view) |v| {
            v.focused = true;
        }
    }

    pub fn getFocusedView(self: *ViewManager) ?*View {
        return self.focused_view;
    }

    pub fn setGeometry(view: *View, geometry: types.Geometry) void {
        view.geometry = geometry;
    }
};

pub const Output = opaque {};
