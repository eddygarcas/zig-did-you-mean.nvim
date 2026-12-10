pub fn dist(a: f32, b: f32) f32 {
    return @fabs(a - b);
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(2.0, dist(1, 3)); }
