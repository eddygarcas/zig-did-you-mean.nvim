const std = @import("std");
pub fn f(gpa: std.mem.Allocator, n: u32) ![]u8 {
    return std.fmt.allocPrint(gpa, "n={d}", .{n});
}
// ---- hidden from the model
test {
    const s = try f(std.testing.allocator, 5);
    defer std.testing.allocator.free(s);
    try std.testing.expectEqualStrings("n=5", s);
}
