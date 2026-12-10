const std = @import("std");
pub fn fields(text: []const u8) usize {
    var it = std.mem.split(u8, text, ",");
    var n: usize = 0;
    while (it.next()) |_| n += 1;
    return n;
}
// ---- hidden from the model
test { try std.testing.expectEqual(3, fields("a,,b")); }
