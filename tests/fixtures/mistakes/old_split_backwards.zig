const std = @import("std");
pub fn base(path: []const u8) []const u8 {
    var it = std.mem.splitBackwards(u8, path, "/");
    return it.first();
}
// ---- hidden from the model
test { try std.testing.expectEqualStrings("c", base("a/b/c")); }
