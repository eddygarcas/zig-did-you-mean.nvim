const std = @import("std");
pub fn greet(buf: []u8, name: []const u8) ![]u8 {
    return std.fmt.bufPrint(buf, "hi {}", .{name});
}
// ---- hidden from the model
test { var b: [16]u8 = undefined; try std.testing.expectEqualStrings("hi zig", try greet(&b, "zig")); }
