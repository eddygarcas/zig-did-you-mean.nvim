pub fn square(x: u32) u32 {
    return x ** 2;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(49, square(7)); }
