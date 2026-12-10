const std = @import("std");
pub fn label(gpa: std.mem.Allocator, n: u32) ![:0]u8 {
    return std.fmt.allocPrintZ(gpa, "n{d}", .{n});
}
// ---- hidden from the model
test { const s = try label(std.testing.allocator, 4); defer std.testing.allocator.free(s); try std.testing.expectEqualStrings("n4", s); }
