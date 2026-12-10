const std = @import("std");
pub fn cName(buf: []u8, n: u32) ![:0]u8 {
    return std.fmt.bufPrintZ(buf, "item{d}", .{n});
}
// ---- hidden from the model
test { var b: [16]u8 = undefined; try std.testing.expectEqualStrings("item7", try cName(&b, 7)); }
