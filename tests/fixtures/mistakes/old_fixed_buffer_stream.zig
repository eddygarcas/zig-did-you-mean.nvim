const std = @import("std");
pub fn render(buf: []u8, n: u32) ![]const u8 {
    var fbs = std.io.fixedBufferStream(buf);
    try fbs.writer().print("n={d}", .{n});
    return fbs.getWritten();
}
// ---- hidden from the model
test { var b: [16]u8 = undefined; try std.testing.expectEqualStrings("n=7", try render(&b, 7)); }
