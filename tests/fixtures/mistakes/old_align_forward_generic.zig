const std = @import("std");
pub fn padded(n: usize) usize {
    return std.mem.alignForwardGeneric(usize, n, 8);
}
// ---- hidden from the model
test { try std.testing.expectEqual(16, padded(9)); }
