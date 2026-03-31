const std = @import("std");
const types = @import("types.zig");

pub const EventType = enum(u32) {
    // 生命周期
    compositor_start = 1,
    compositor_stop = 2,
    // 输出
    output_add = 10,
    output_remove = 11,
    output_layout_change = 12,
    // 窗口
    view_add = 20,
    view_remove = 21,
    view_focus = 22,
    view_unfocus = 23,
    view_map = 24,
    view_unmap = 25,
    view_move = 26,
    view_resize = 27,
    // 输入
    key_press = 30,
    key_release = 31,
    button_press = 32,
    button_release = 33,
    pointer_motion = 34,
    // 渲染
    pre_render = 40,
    post_render = 41,
    // 配置
    config_reload = 50,
    keybind_trigger = 51,
};

// 事件数据结构
pub const Geometry = struct {
    x: i32,
    y: i32,
    width: u32,
    height: u32,
};

pub const KeyEvent = struct {
    keycode: u32,
    keysym: u32,
    modifiers: types.Modifiers,
    handled: bool,
};

pub const ViewEvent = struct {
    view: u64,
    old_geometry: ?Geometry,
    new_geometry: ?Geometry,
};

pub const ButtonEvent = struct {
    button: u32,
    state: types.ButtonState,
    x: i32,
    y: i32,
};

pub const KeybindEvent = struct {
    command: []const u8,
    view: ?u64,
};

pub const EventData = union(EventType) {
    // 生命周期
    compositor_start: void,
    compositor_stop: void,
    // 输出
    output_add: u64,
    output_remove: u64,
    output_layout_change: void,
    // 窗口
    view_add: u64,
    view_remove: u64,
    view_focus: u64,
    view_unfocus: u64,
    view_map: u64,
    view_unmap: u64,
    view_move: ViewEvent,
    view_resize: ViewEvent,
    // 输入
    key_press: KeyEvent,
    key_release: KeyEvent,
    button_press: ButtonEvent,
    button_release: ButtonEvent,
    pointer_motion: Geometry,
    // 渲染
    pre_render: void,
    post_render: void,
    // 配置
    config_reload: void,
    keybind_trigger: KeybindEvent,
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
