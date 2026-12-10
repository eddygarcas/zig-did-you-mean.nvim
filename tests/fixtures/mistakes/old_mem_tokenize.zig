const std = @import("std");
pub fn words(text: []const u8) usize {
    var it = std.mem.tokenize(u8, text, " ");
    var n: usize = 0;
    while (it.next()) |_| n += 1;
    return n;
}
// ---- hidden from the model
test { try std.testing.expectEqual(2, words("  a   b ")); }
