const std = @import("std");

pub fn isGreeting(text: []const u8) bool {
    // goal: true if the text starts with "hello", like Ruby's start_with?
}

test "isGreeting" {
    try std.testing.expect(isGreeting("hello world"));
    try std.testing.expect(!isGreeting("hi"));
}
// ---- hidden from the model
test "isGreeting more" {
    try std.testing.expect(!isGreeting("hell"));
    try std.testing.expect(isGreeting("hello"));
}
