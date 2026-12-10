const std = @import("std");
pub fn hex(buf: []u8, bytes: []const u8) ![]u8 {
    return std.fmt.bufPrint(buf, "{s}", .{std.fmt.fmtSliceHexLower(bytes)});
}
// ---- hidden from the model
test { var b: [8]u8 = undefined; try std.testing.expectEqualStrings("0aff", try hex(&b, &.{ 10, 255 })); }
