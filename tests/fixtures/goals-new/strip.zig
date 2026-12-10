const std = @import("std");

pub fn strip(text: []const u8) []const u8 {
    // goal: the text without the spaces, tabs and newlines at its start and end, like Ruby's strip
}

test "strip" {
    try std.testing.expectEqualStrings("hi there", strip("  hi there\n"));
}
// ---- hidden from the model
test "strip more" {
    try std.testing.expectEqualStrings("", strip(" \t "));
    try std.testing.expectEqualStrings("a", strip("a"));
}
