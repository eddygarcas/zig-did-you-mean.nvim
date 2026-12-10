const std = @import("std");
pub fn fullName(gpa: std.mem.Allocator, first: []const u8, last: []const u8) ![]u8 {
    return first + " " + last;
}
// ---- hidden from the model
test { const s = try fullName(std.testing.allocator, "Ada", "Lovelace"); defer std.testing.allocator.free(s); try std.testing.expectEqualStrings("Ada Lovelace", s); }
