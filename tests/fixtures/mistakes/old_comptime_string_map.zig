const std = @import("std");
const keywords = std.ComptimeStringMap(u8, .{ .{ "if", 1 }, .{ "else", 2 } });
pub fn keyword(s: []const u8) ?u8 {
    return keywords.get(s);
}
// ---- hidden from the model
test { try std.testing.expectEqual(2, keyword("else").?); }
