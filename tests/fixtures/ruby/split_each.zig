const std = @import("std");
pub fn countWords(text: []const u8) usize {
    const words = std.mem.tokenizeScalar(u8, text, ' ');
    var n: usize = 0;
    for (words) |_| n += 1;
    return n;
}
// ---- hidden from the model
test { try std.testing.expectEqual(3, countWords("a b c")); }
