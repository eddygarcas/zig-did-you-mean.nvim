const std = @import("std");
pub fn quoted(buf: []u8, s: []const u8) ![]u8 {
    return std.mem.print(buf, "\"{}\"", .{std.zig.fmtEscapes(s)});
}
// ---- hidden from the model
test { var b: [16]u8 = undefined; try std.testing.expectEqualStrings("\"a\\nb\"", try quoted(&b, "a\nb")); }
