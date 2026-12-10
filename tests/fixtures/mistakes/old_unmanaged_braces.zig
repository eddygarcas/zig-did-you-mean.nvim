const std = @import("std");
pub fn one(gpa: std.mem.Allocator) !usize {
    var list = std.ArrayListUnmanaged(u8){};
    defer list.deinit(gpa);
    try list.append(gpa, 1);
    return list.items.len;
}
// ---- hidden from the model
test { try std.testing.expectEqual(1, try one(std.testing.allocator)); }
