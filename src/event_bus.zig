const std = @import("std");
const types = @import("types.zig");

pub const EventType = enum(u32) {
    compositor_start = 0x0001,
    compositor_stop = 0x0002,

    view_create = 0x0100,
    view_destroy = 0x0101,
    view_map = 0x0102,
    view_unmap = 0x0103,
    view_move = 0x0104,
    view_resize = 0x0105,
    view_focus = 0x0106,
    view_request_move = 0x0107,
    view_request_resize = 0x0108,

    output_add = 0x0200,
    output_remove = 0x0201,
    output_frame = 0x0202,
    output_frame_pre = 0x0203,
    output_frame_post = 0x0204,

    pointer_motion = 0x0300,
    pointer_button = 0x0301,
    pointer_axis = 0x0302,
    keyboard_key = 0x0303,
    keyboard_modifiers = 0x0304,
    touch_down = 0x0305,
    touch_up = 0x0306,
    touch_motion = 0x0307,

    plugin_load = 0x0400,
    plugin_unload = 0x0401,

    custom_start = 0x8000,
};

pub const ViewRequestMove = struct {
    view_id: u64,
};

pub const ViewRequestResize = struct {
    view_id: u64,
    edges: u32,
};

pub const PointerMotion = struct {
    x: f64,
    y: f64,
    dx: f64,
    dy: f64,
};

pub const PointerButton = struct {
    button: u32,
    state: types.ButtonState,
};

pub const PointerAxis = struct {
    axis: enum(u32) {
        vertical_scroll = 0,
        horizontal_scroll = 1,
    },
    delta: f64,
    delta_discrete: i32,
};

pub const KeyboardKey = struct {
    keycode: u32,
    keysym: u32,
    state: types.KeyState,
    modifiers: types.Modifiers,
};

pub const KeyboardModifiers = struct {
    modifiers: types.Modifiers,
};

pub const TouchEvent = struct {
    id: i32,
    x: f64,
    y: f64,
};

pub const PluginEvent = struct {
    name: []const u8,
    handle: ?*anyopaque,
};

pub const EventData = union(EventType) {
    compositor_start: void,
    compositor_stop: void,
    view_create: u64,
    view_destroy: u64,
    view_map: u64,
    view_unmap: u64,
    view_move: u64,
    view_resize: u64,
    view_focus: u64,
    view_request_move: ViewRequestMove,
    view_request_resize: ViewRequestResize,
    output_add: u64,
    output_remove: u64,
    output_frame: u64,
    output_frame_pre: u64,
    output_frame_post: u64,
    pointer_motion: PointerMotion,
    pointer_button: PointerButton,
    pointer_axis: PointerAxis,
    keyboard_key: KeyboardKey,
    keyboard_modifiers: KeyboardModifiers,
    touch_down: TouchEvent,
    touch_up: TouchEvent,
    touch_motion: TouchEvent,
    plugin_load: PluginEvent,
    plugin_unload: PluginEvent,
    custom_start: void,
};

pub const Event = struct {
    event_type: EventType,
    timestamp: u64,
    data: EventData,

    pub fn init(event_type: EventType, data: EventData) Event {
        return .{
            .event_type = event_type,
            .timestamp = @intCast(std.time.milliTimestamp()),
            .data = data,
        };
    }
};

pub const EventBus = struct {
    const Subscription = struct {
        id: u64,
        event_type: EventType,
        callback: *const fn (*Event) void,
        priority: i32,
        active: bool,
    };

    const Allocator = std.mem.Allocator;

    subscriptions: std.ArrayListUnmanaged(Subscription) = .{},
    next_id: u64 = 1,
    allocator: Allocator,

    pub fn init(allocator: Allocator) EventBus {
        return .{
            .subscriptions = .{},
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *EventBus) void {
        self.subscriptions.deinit(self.allocator);
    }

    pub const SubscriptionHandle = struct {
        id: u64,
    };

    pub fn subscribe(
        self: *EventBus,
        event_type: EventType,
        callback: *const fn (*Event) void,
        priority: i32,
    ) !SubscriptionHandle {
        const id = self.next_id;
        self.next_id += 1;

        try self.subscriptions.append(self.allocator, .{
            .id = id,
            .event_type = event_type,
            .callback = callback,
            .priority = priority,
            .active = true,
        });

        std.sort.insertion(Subscription, self.subscriptions.items, {}, struct {
            fn lessThan(_: void, a: Subscription, b: Subscription) bool {
                return a.priority > b.priority;
            }
        }.lessThan);

        return .{ .id = id };
    }

    pub fn unsubscribe(self: *EventBus, handle: SubscriptionHandle) void {
        for (self.subscriptions.items) |*sub| {
            if (sub.id == handle.id) {
                sub.active = false;
                return;
            }
        }
    }

    pub fn emit(self: *EventBus, event: Event) void {
        var event_ptr = event;
        for (self.subscriptions.items) |sub| {
            if (sub.active and sub.event_type == event.event_type) {
                sub.callback(&event_ptr);
            }
        }
    }

    pub fn emitTyped(self: *EventBus, event_type: EventType, data: EventData) void {
        const event = Event.init(event_type, data);
        self.emit(event);
    }
};
