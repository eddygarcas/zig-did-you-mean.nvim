const std = @import("std");
const Color = enum { red, green };
pub fn name(c: Color) []const u8 {
    return std.meta.tagName(c);
}
// ---- hidden from the model
test { try std.testing.expectEqualStrings("green", name(.green)); }
