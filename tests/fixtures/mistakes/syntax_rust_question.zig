const std = @import("std");
pub fn parse(s: []const u8) !u32 {
    const n = std.fmt.parseInt(u32, s, 10)?;
    return n + 1;
}
// ---- hidden from the model
test { try std.testing.expectEqual(5, try parse("4")); try std.testing.expectError(error.InvalidCharacter, parse("x")); }
