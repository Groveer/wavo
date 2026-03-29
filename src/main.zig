const std = @import("std");
const compositor = @import("compositor.zig");

pub fn main() anyerror!void {
    // Use GPA for memory management
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize compositor
    var comp = try compositor.Compositor.init(allocator);
    defer comp.deinit();

    // Run compositor main loop
    try comp.run();
}
