pub fn half(x: i32) i32 {
    const debug = x;
    return @divTrunc(x, 2);
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(2, half(5)); }
