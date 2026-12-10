const std = @import("std");
pub fn put(dst: []u8, src: []const u8) void {
    std.mem.copy(u8, dst, src);
}
// ---- hidden from the model
test {
    var buf: [5]u8 = @splat('-');
    put(&buf, "ab");
    try std.testing.expectEqualStrings("ab---", &buf);
}
