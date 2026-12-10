// expect: var list = std.ArrayList(u8).empty; => var list: std.ArrayList(u8) = .empty;
const std = @import("std");
pub fn f(gpa: std.mem.Allocator) !usize {
    var list = std.ArrayList(u8).empty;
    defer list.deinit(gpa);
    try list.append(gpa, 1);
    return list.items.len;
}
// ---- hidden
test {
    try std.testing.expectEqual(1, try f(std.testing.allocator));
}
