const std = @import("std");

pub fn reversed(gpa: std.mem.Allocator, text: []const u8) ![]u8 {
    // goal: return a new string with the characters of the text in reverse order, like Ruby's reverse
}

test "reversed" {
    const s = try reversed(std.testing.allocator, "abc");
    defer std.testing.allocator.free(s);
    try std.testing.expectEqualStrings("cba", s);
}
// ---- hidden from the model
test "reversed more" {
    const t = try reversed(std.testing.allocator, "Zig!"); defer std.testing.allocator.free(t); try std.testing.expectEqualStrings("!giZ", t);
}
