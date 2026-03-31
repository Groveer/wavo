const std = @import("std");

const wl = @import("wayland").server.wl;
const wlr = @import("wlroots");

const Server = @import("server.zig").Server;
const event_bus = @import("event_bus.zig");
const gpa = std.heap.c_allocator;

pub const View = struct {
    server: *Server,
    link: wl.list.Link = undefined,
    xdg_toplevel: *wlr.XdgToplevel,
    scene_tree: *wlr.SceneTree,

    x: i32 = 0,
    y: i32 = 0,
    is_floating: bool = false,
    is_fullscreen: bool = false,

    commit: wl.Listener(*wlr.Surface) = .init(handleCommit),
    map: wl.Listener(void) = .init(handleMap),
    unmap: wl.Listener(void) = .init(handleUnmap),
    destroy_listener: wl.Listener(void) = .init(handleDestroy),
    request_move: wl.Listener(*wlr.XdgToplevel.event.Move) = .init(handleRequestMove),
    request_resize: wl.Listener(*wlr.XdgToplevel.event.Resize) = .init(handleRequestResize),

    pub fn create(server: *Server, xdg_toplevel: *wlr.XdgToplevel, scene_tree: *wlr.SceneTree) !*View {
        const view = try gpa.create(View);
        view.* = .{
            .server = server,
            .xdg_toplevel = xdg_toplevel,
            .scene_tree = scene_tree,
        };

        // Set node.data so viewAt can find the view
        scene_tree.node.data = view;
        xdg_toplevel.base.data = scene_tree;

        // Connect event listeners
        xdg_toplevel.base.surface.events.commit.add(&view.commit);
        xdg_toplevel.base.surface.events.map.add(&view.map);
        xdg_toplevel.base.surface.events.unmap.add(&view.unmap);
        xdg_toplevel.events.destroy.add(&view.destroy_listener);
        xdg_toplevel.events.request_move.add(&view.request_move);
        xdg_toplevel.events.request_resize.add(&view.request_resize);

        return view;
    }

    pub fn destroy(view: *View) void {
        view.close();
    }

    pub fn close(view: *View) void {
        view.xdg_toplevel.sendClose();
    }

    pub fn focus(view: *View) void {
        view.server.focusView(view, view.xdg_toplevel.base.surface);
    }

    pub fn setGeometry(view: *View, x: i32, y: i32) void {
        view.x = x;
        view.y = y;
        view.scene_tree.node.setPosition(x, y);
    }

    fn handleCommit(listener: *wl.Listener(*wlr.Surface), _: *wlr.Surface) void {
        const view: *View = @fieldParentPtr("commit", listener);
        if (view.xdg_toplevel.base.initial_commit) {
            _ = view.xdg_toplevel.setSize(0, 0);
        }
    }

    fn handleMap(listener: *wl.Listener(void)) void {
        const view: *View = @fieldParentPtr("map", listener);
        view.server.toplevels.prepend(view);

        // 发送 view_map 事件
        view.server.event_bus.emitTyped(.view_map, .{ .view_map = @intFromPtr(view) });

        view.focus();
    }

    fn handleUnmap(listener: *wl.Listener(void)) void {
        const view: *View = @fieldParentPtr("unmap", listener);

        // 发送 view_unmap 事件
        view.server.event_bus.emitTyped(.view_unmap, .{ .view_unmap = @intFromPtr(view) });

        view.link.remove();
        if (view.server.focused_view == view) {
            view.server.focused_view = null;
        }
    }

    fn handleDestroy(listener: *wl.Listener(void)) void {
        const view: *View = @fieldParentPtr("destroy_listener", listener);

        view.commit.link.remove();
        view.map.link.remove();
        view.unmap.link.remove();
        view.destroy_listener.link.remove();
        view.request_move.link.remove();
        view.request_resize.link.remove();

        gpa.destroy(view);
    }

    fn handleRequestMove(
        listener: *wl.Listener(*wlr.XdgToplevel.event.Move),
        _: *wlr.XdgToplevel.event.Move,
    ) void {
        const view: *View = @fieldParentPtr("request_move", listener);
        const server = view.server;
        server.grabbed_view = view;
        server.cursor_mode = .move;
        server.grab_x = server.cursor.x - @as(f64, @floatFromInt(view.x));
        server.grab_y = server.cursor.y - @as(f64, @floatFromInt(view.y));
    }

    fn handleRequestResize(
        listener: *wl.Listener(*wlr.XdgToplevel.event.Resize),
        event: *wlr.XdgToplevel.event.Resize,
    ) void {
        const view: *View = @fieldParentPtr("request_resize", listener);
        const server = view.server;

        server.grabbed_view = view;
        server.cursor_mode = .resize;
        server.resize_edges = event.edges;

        const box = view.xdg_toplevel.base.geometry;

        const border_x = view.x + box.x + if (event.edges.right) box.width else 0;
        const border_y = view.y + box.y + if (event.edges.bottom) box.height else 0;
        server.grab_x = server.cursor.x - @as(f64, @floatFromInt(border_x));
        server.grab_y = server.cursor.y - @as(f64, @floatFromInt(border_y));

        server.grab_box = box;
        server.grab_box.x += view.x;
        server.grab_box.y += view.y;
    }
};
