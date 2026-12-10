const std = @import("std");
pub fn f(gpa: std.mem.Allocator) !usize {
    var list: std.ArrayListUnmanaged(u8) = .empty;
    defer list.deinit(gpa);
    try list.append(gpa, 7);
    return list.items.len;
}
// ---- hidden from the model
test {
    try std.testing.expectEqual(1, try f(std.testing.allocator));
}
