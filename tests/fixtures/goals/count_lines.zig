const std = @import("std");

pub fn countLines(text: []const u8) usize {
    // goal: count how many lines the text has (a last line without a newline counts too)
}

test "countLines" {
    try std.testing.expectEqual(3, countLines("a\nb\nc"));
    try std.testing.expectEqual(2, countLines("a\nb\n"));
    try std.testing.expectEqual(0, countLines(""));
}
// ---- hidden from the model
test "countLines more" {
    try std.testing.expectEqual(1, countLines("one"));
    try std.testing.expectEqual(4, countLines("a\n\nb\nc\n"));
}
