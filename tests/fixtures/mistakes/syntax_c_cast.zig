pub fn low(x: u32) u8 {
    return (u8)x;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(0x34, low(0x1234)); }
