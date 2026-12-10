const std = @import("std");

pub fn countWord(text: []const u8, word: []const u8) usize {
    // goal: count how many times the word appears in the text, as whole words separated by spaces
}

test "countWord" {
    try std.testing.expectEqual(2, countWord("the cat and the dog", "the"));
    try std.testing.expectEqual(0, countWord("theme", "the"));
}
// ---- hidden from the model
test "countWord more" {
    try std.testing.expectEqual(3, countWord("go go go", "go"));
    try std.testing.expectEqual(1, countWord("a the", "the"));
}
