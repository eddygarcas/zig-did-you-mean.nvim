const std = @import("std");
pub fn position(s: []const u8) ?usize {
    return std.mem.indexOf(u8, s, "=>");
}
// ---- hidden from the model
test { try std.testing.expectEqual(2, position("a => b").?); }
