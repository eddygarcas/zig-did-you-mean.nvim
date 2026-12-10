pub fn whole(x: f32) i32 {
    return @floatToInt(i32, x);
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(-3, whole(-3.7)); }
