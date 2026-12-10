const std = @import("std");
pub fn shout(gpa: std.mem.Allocator, s: []const u8) ![]u8 {
    return s.upcase;
}
// ---- hidden from the model
test { const s = try shout(std.testing.allocator, "hi"); defer std.testing.allocator.free(s); try std.testing.expectEqualStrings("HI", s); }
