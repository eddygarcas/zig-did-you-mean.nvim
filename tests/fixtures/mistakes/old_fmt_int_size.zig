const std = @import("std");
pub fn size(buf: []u8, n: u64) ![]u8 {
    return std.mem.print(buf, "{}", .{std.fmt.fmtIntSizeDec(n)});
}
// ---- hidden from the model
test { var b: [16]u8 = undefined; try std.testing.expectEqualStrings("2kB", try size(&b, 2000)); }
