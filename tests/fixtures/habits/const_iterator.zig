const std = @import("std");

pub fn wordCount(text: []const u8) usize {
    const words = std.mem.tokenizeScalar(u8, text, ' ');
    var n: usize = 0;
    while (words.next()) |_| n += 1;
    return n;
}
// ---- hidden from the model
test { try std.testing.expectEqual(3, wordCount("a bb ccc")); }
