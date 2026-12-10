const std = @import("std");

pub fn countVowels(word: []const u8) usize {
    // goal: count the vowels (a, e, i, o, u) in the word, upper or lower case
}

test "countVowels" {
    try std.testing.expectEqual(5, countVowels("Education"));
    try std.testing.expectEqual(0, countVowels("xyz"));
}
// ---- hidden from the model
test "countVowels more" {
    try std.testing.expectEqual(4, countVowels("AEIou"[0..4]));
    try std.testing.expectEqual(2, countVowels("Zig is"));
}
