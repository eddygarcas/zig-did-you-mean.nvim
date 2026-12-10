const std = @import("std");
fn less(_: void, a: u32, b: u32) std.math.Order {
    return std.math.order(a, b);
}
pub fn smallest(gpa: std.mem.Allocator, items: []const u32) !?u32 {
    var q = std.PriorityQueue(u32, void, less).init(gpa, {});
    defer q.deinit();
    for (items) |x| try q.add(x);
    return q.removeOrNull();
}
// ---- hidden from the model
test { try std.testing.expectEqual(1, (try smallest(std.testing.allocator, &.{ 5, 1, 3 })).?); }
