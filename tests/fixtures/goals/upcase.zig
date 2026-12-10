const std = @import("std");

pub fn shout(gpa: std.mem.Allocator, text: []const u8) ![]u8 {
    // goal: return a new string with the text in upper case, like Ruby's upcase
}

test "shout" {
    const s = try shout(std.testing.allocator, "hi there");
    defer std.testing.allocator.free(s);
    try std.testing.expectEqualStrings("HI THERE", s);
}
// ---- hidden from the model
test "shout more" {
    const t = try shout(std.testing.allocator, "Zig 0.17!"); defer std.testing.allocator.free(t); try std.testing.expectEqualStrings("ZIG 0.17!", t);
}
