const std = @import("std");
pub fn render(gpa: std.mem.Allocator, n: u32) ![]u8 {
    var out = std.ArrayList(u8).init(gpa);
    errdefer out.deinit();
    try out.writer().print("n={d}", .{n});
    return out.toOwnedSlice();
}
// ---- hidden from the model
test {
    const s = try render(std.testing.allocator, 7);
    defer std.testing.allocator.free(s);
    try std.testing.expectEqualStrings("n=7", s);
}
