const std = @import("std");
pub fn strip(s: []const u8) []const u8 {
    return std.mem.trimLeft(u8, s, " ");
}
// ---- hidden from the model
test { try std.testing.expectEqualStrings("x ", strip("  x ")); }
