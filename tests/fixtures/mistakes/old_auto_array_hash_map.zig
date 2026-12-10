const std = @import("std");
pub fn distinct(gpa: std.mem.Allocator, items: []const u32) !usize {
    var seen = std.AutoArrayHashMap(u32, void).init(gpa);
    defer seen.deinit();
    for (items) |x| try seen.put(x, {});
    return seen.count();
}
// ---- hidden from the model
test { try std.testing.expectEqual(2, try distinct(std.testing.allocator, &.{ 1, 2, 1 })); }
