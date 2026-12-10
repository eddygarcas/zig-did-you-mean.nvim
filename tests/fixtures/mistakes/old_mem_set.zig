const std = @import("std");
pub fn clear(dst: []u8) void {
    std.mem.set(u8, dst, 0);
}
// ---- hidden from the model
test {
    var buf: [3]u8 = .{ 1, 2, 3 };
    clear(&buf);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0 }, &buf);
}
