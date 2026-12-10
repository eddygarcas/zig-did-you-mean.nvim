const std = @import("std");

pub fn capitalize(gpa: std.mem.Allocator, text: []const u8) ![]u8 {
    // goal: a new string with the first letter upper case and the rest lower case, like Ruby's capitalize
}

test "capitalize" {
    const s = try capitalize(std.testing.allocator, "hELLO");
    defer std.testing.allocator.free(s);
    try std.testing.expectEqualStrings("Hello", s);
}
// ---- hidden from the model
test "capitalize more" {
    const a = try capitalize(std.testing.allocator, ""); defer std.testing.allocator.free(a); try std.testing.expectEqualStrings("", a);
    const b = try capitalize(std.testing.allocator, "zig"); defer std.testing.allocator.free(b); try std.testing.expectEqualStrings("Zig", b);
}
