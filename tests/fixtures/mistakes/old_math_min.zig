const std = @import("std");
pub fn low(a: u8, b: u8) u8 {
    return std.math.min(a, b);
}
// ---- hidden from the model
test { try std.testing.expectEqual(2, low(9, 2)); }
