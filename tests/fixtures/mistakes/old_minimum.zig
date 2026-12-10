pub fn low(a: u8, b: u8) u8 {
    return @minimum(a, b);
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(3, low(3, 9)); }
