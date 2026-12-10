const std = @import("std");
pub fn put(w: *std.Io.Writer, n: u32) !void {
    try std.fmt.format(w, "n={d}", .{n});
}
// ---- hidden from the model
test { var b: [8]u8 = undefined; var w: std.Io.Writer = .fixed(&b); try put(&w, 3); try std.testing.expectEqualStrings("n=3", w.buffered()); }
