const std = @import("std");
const Row = struct { n: u32 };
pub fn count(allocator: std.mem.Allocator) !usize {
    var rows = try std.ArrayList(Row).init(allocator);
    defer rows.deinit();
    try rows.append(.{ .n = 1 });
    try rows.append(.{ .n = 2 });
    return rows.items.len;
}
// ---- hidden from the model
test {
    try std.testing.expectEqual(2, try count(std.testing.allocator));
}
