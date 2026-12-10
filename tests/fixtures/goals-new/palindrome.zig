const std = @import("std");

pub fn isPalindrome(text: []const u8) bool {
    // goal: true if the text reads the same backwards, like Ruby's text == text.reverse
}

test "isPalindrome" {
    try std.testing.expect(isPalindrome("racecar"));
    try std.testing.expect(!isPalindrome("ruby"));
}
// ---- hidden from the model
test "isPalindrome more" {
    try std.testing.expect(isPalindrome(""));
    try std.testing.expect(isPalindrome("abba"));
    try std.testing.expect(!isPalindrome("ab"));
}
