pub fn clamp(x: i32) i32 {
    if x > 10 {
        return 10;
    }
    return x;
}
// ---- hidden from the model
test { const t = @import("std").testing; try t.expectEqual(10, clamp(42)); try t.expectEqual(3, clamp(3)); }
