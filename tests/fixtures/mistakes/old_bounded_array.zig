const std = @import("std");
pub fn firstTwo(items: []const u8) u8 {
    var picked = std.BoundedArray(u8, 4){};
    picked.appendAssumeCapacity(items[0]);
    picked.appendAssumeCapacity(items[1]);
    return picked.slice()[0] + picked.slice()[1];
}
// ---- hidden from the model
test { try std.testing.expectEqual(3, firstTwo(&.{ 1, 2, 9 })); }
