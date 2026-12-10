pub fn low(x: u32) u8 {
    return @intCast(u8, x);
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(200, low(200)); }
