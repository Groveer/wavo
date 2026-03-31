const std = @import("std");

const wl = @import("wayland").server.wl;
const wlr = @import("wlroots");

const Server = @import("server.zig").Server;
const View = @import("view.zig").View;

pub const CursorMode = enum { passthrough, move, resize };

pub const ViewAtResult = struct {
    view: *View,
    surface: *wlr.Surface,
    sx: f64,
    sy: f64,
};

pub fn viewAt(server: *Server, lx: f64, ly: f64) ?ViewAtResult {
    var sx: f64 = undefined;
    var sy: f64 = undefined;
    if (server.scene.tree.node.at(lx, ly, &sx, &sy)) |node| {
        if (node.type != .buffer) return null;
        const scene_buffer = wlr.SceneBuffer.fromNode(node);
        const scene_surface = wlr.SceneSurface.tryFromBuffer(scene_buffer) orelse return null;

        var it: ?*wlr.SceneTree = node.parent;
        while (it) |n| : (it = n.node.parent) {
            if (@as(?*View, @ptrCast(@alignCast(n.node.data)))) |view| {
                return ViewAtResult{
                    .view = view,
                    .surface = scene_surface.surface,
                    .sx = sx,
                    .sy = sy,
                };
            }
        }
    }
    return null;
}

pub fn processCursorMotion(server: *Server, time_msec: u32) void {
    switch (server.cursor_mode) {
        .passthrough => if (viewAt(server, server.cursor.x, server.cursor.y)) |res| {
            server.seat.pointerNotifyEnter(res.surface, res.sx, res.sy);
            server.seat.pointerNotifyMotion(time_msec, res.sx, res.sy);
        } else {
            server.cursor.setXcursor(server.cursor_mgr, "default");
            server.seat.pointerClearFocus();
        },
        .move => {
            const view = server.grabbed_view.?;
            view.x = @as(i32, @intFromFloat(server.cursor.x - server.grab_x));
            view.y = @as(i32, @intFromFloat(server.cursor.y - server.grab_y));
            view.scene_tree.node.setPosition(view.x, view.y);
        },
        .resize => {
            const view = server.grabbed_view.?;
            const border_x = @as(i32, @intFromFloat(server.cursor.x - server.grab_x));
            const border_y = @as(i32, @intFromFloat(server.cursor.y - server.grab_y));

            var new_left = server.grab_box.x;
            var new_right = server.grab_box.x + server.grab_box.width;
            var new_top = server.grab_box.y;
            var new_bottom = server.grab_box.y + server.grab_box.height;

            if (server.resize_edges.top) {
                new_top = border_y;
                if (new_top >= new_bottom)
                    new_top = new_bottom - 1;
            } else if (server.resize_edges.bottom) {
                new_bottom = border_y;
                if (new_bottom <= new_top)
                    new_bottom = new_top + 1;
            }

            if (server.resize_edges.left) {
                new_left = border_x;
                if (new_left >= new_right)
                    new_left = new_right - 1;
            } else if (server.resize_edges.right) {
                new_right = border_x;
                if (new_right <= new_left)
                    new_right = new_left + 1;
            }

            view.x = new_left - view.xdg_toplevel.base.geometry.x;
            view.y = new_top - view.xdg_toplevel.base.geometry.y;
            view.scene_tree.node.setPosition(view.x, view.y);

            const new_width = new_right - new_left;
            const new_height = new_bottom - new_top;
            _ = view.xdg_toplevel.setSize(new_width, new_height);
        },
    }
}

pub fn cursorMotion(
    listener: *wl.Listener(*wlr.Pointer.event.Motion),
    event: *wlr.Pointer.event.Motion,
) void {
    const server: *Server = @fieldParentPtr("cursor_motion", listener);
    server.cursor.move(event.device, event.delta_x, event.delta_y);
    processCursorMotion(server, event.time_msec);
}

pub fn cursorMotionAbsolute(
    listener: *wl.Listener(*wlr.Pointer.event.MotionAbsolute),
    event: *wlr.Pointer.event.MotionAbsolute,
) void {
    const server: *Server = @fieldParentPtr("cursor_motion_absolute", listener);
    server.cursor.warpAbsolute(event.device, event.x, event.y);
    processCursorMotion(server, event.time_msec);
}

pub fn cursorButton(
    listener: *wl.Listener(*wlr.Pointer.event.Button),
    event: *wlr.Pointer.event.Button,
) void {
    const server: *Server = @fieldParentPtr("cursor_button", listener);
    _ = server.seat.pointerNotifyButton(event.time_msec, event.button, event.state);
    if (event.state == .released) {
        server.cursor_mode = .passthrough;
    } else if (viewAt(server, server.cursor.x, server.cursor.y)) |res| {
        server.focusView(res.view, res.surface);
    }
}

pub fn cursorAxis(
    listener: *wl.Listener(*wlr.Pointer.event.Axis),
    event: *wlr.Pointer.event.Axis,
) void {
    const server: *Server = @fieldParentPtr("cursor_axis", listener);
    server.seat.pointerNotifyAxis(
        event.time_msec,
        event.orientation,
        event.delta,
        event.delta_discrete,
        event.source,
        event.relative_direction,
    );
}

pub fn cursorFrame(listener: *wl.Listener(*wlr.Cursor), _: *wlr.Cursor) void {
    const server: *Server = @fieldParentPtr("cursor_frame", listener);
    server.seat.pointerNotifyFrame();
}

pub fn requestSetCursor(
    listener: *wl.Listener(*wlr.Seat.event.RequestSetCursor),
    event: *wlr.Seat.event.RequestSetCursor,
) void {
    const server: *Server = @fieldParentPtr("request_set_cursor", listener);
    if (event.seat_client == server.seat.pointer_state.focused_client)
        server.cursor.setSurface(event.surface, event.hotspot_x, event.hotspot_y);
}
