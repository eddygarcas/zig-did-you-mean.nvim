const std = @import("std");
pub fn logOf(x: f64) f64 {
    return std.math.ln(x);
}
// ---- hidden from the model
test { try std.testing.expectEqual(0.0, logOf(1)); }
