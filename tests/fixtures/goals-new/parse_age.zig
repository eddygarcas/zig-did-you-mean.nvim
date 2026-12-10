const std = @import("std");

pub fn parseAge(text: []const u8) !u8 {
    // goal: the age in the text as a number; an error if it isn't a number or is over 150, like Ruby's Integer(text) raising
}

test "parseAge" {
    try std.testing.expectEqual(42, try parseAge("42"));
    try std.testing.expectError(error.InvalidCharacter, parseAge("abc"));
}
// ---- hidden from the model
test "parseAge more" {
    try std.testing.expectEqual(0, try parseAge("0"));
    try std.testing.expect(std.meta.isError(parseAge("200")));
    try std.testing.expect(std.meta.isError(parseAge("")));
}
