const std = @import("std");
pub fn f(buf: []u8, n: u32) ![]u8 {
    return std.fmt.bufPrint(buf, "{d}", .{n});
}
// ---- hidden from the model
test {
    var b: [8]u8 = undefined;
    try std.testing.expectEqualStrings("42", try f(&b, 42));
}
