pub fn sign(x: i32) i32 {
    return x > 0 ? 1 : 0;
}
// ---- hidden from the model
test { const t = @import("std").testing; try t.expectEqual(1, sign(5)); try t.expectEqual(0, sign(-2)); }
