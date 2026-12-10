const std = @import("std");
pub fn next(s: []const u8) !i32 {
    const n = std.fmt.parseInt(i32, s, 10);
    return n + 1;
}
// ---- hidden from the model
test { try std.testing.expectEqual(42, try next("41")); }
