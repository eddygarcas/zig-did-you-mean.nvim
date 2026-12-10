const std = @import("std");

pub fn longestWord(text: []const u8) []const u8 {
    // goal: return the longest word in the text (words are separated by spaces)
}

test "longestWord" {
    try std.testing.expectEqualStrings("banana", longestWord("an apple banana kiwi"));
    try std.testing.expectEqualStrings("", longestWord(""));
}
// ---- hidden from the model
test "longestWord more" {
    try std.testing.expectEqualStrings("three", longestWord("one three two"));
    try std.testing.expectEqualStrings("a", longestWord("a"));
}
