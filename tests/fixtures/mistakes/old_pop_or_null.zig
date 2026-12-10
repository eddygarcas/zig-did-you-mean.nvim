const std = @import("std");
pub fn last(gpa: std.mem.Allocator) !?u8 {
    var list: std.ArrayList(u8) = .empty;
    defer list.deinit(gpa);
    try list.append(gpa, 7);
    return list.popOrNull();
}
// ---- hidden from the model
test { try std.testing.expectEqual(7, (try last(std.testing.allocator)).?); }
