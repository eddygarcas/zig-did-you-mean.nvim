const std = @import("std");
pub fn label(buf: []u8, n: i32) ![]u8 {
    return n.to_s;
}
// ---- hidden from the model
test { var b: [16]u8 = undefined; try std.testing.expectEqualStrings("42", try label(&b, 42)); }
