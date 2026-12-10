const std = @import("std");
pub fn dist(a: f32, b: f32) f32 {
    return std.math.fabs(a - b);
}
// ---- hidden from the model
test { try std.testing.expectEqual(1.5, dist(1, 2.5)); }
