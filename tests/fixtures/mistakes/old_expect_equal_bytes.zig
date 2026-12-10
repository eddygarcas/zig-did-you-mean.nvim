const std = @import("std");
pub fn same(a: []const u8, b: []const u8) !void {
    try std.testing.expectEqualBytes(a, b);
}
// ---- hidden from the model
test { try same("ab", "ab"); try std.testing.expectError(error.TestExpectedEqual, same("ab", "ac")); }
