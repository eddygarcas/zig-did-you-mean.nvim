const std = @import("std");
const Row = struct { n: u32 };
pub fn count(allocator: std.mem.Allocator) !usize {
    var rows = try std.ArrayList(Row).init(allocator);
    defer rows.deinit(allocator);
    try rows.append(allocator, .{ .n = 1 });
    return rows.items.len;
}
// ---- hidden from the model
test {
    try std.testing.expectEqual(1, try count(std.testing.allocator));
}
