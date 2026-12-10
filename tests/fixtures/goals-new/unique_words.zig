const std = @import("std");

pub fn uniqueWords(gpa: std.mem.Allocator, text: []const u8) !usize {
    // goal: how many different words the text has (words are separated by spaces), like Ruby's text.split.uniq.size
}

test "uniqueWords" {
    try std.testing.expectEqual(3, try uniqueWords(std.testing.allocator, "a b a c"));
}
// ---- hidden from the model
test "uniqueWords more" {
    try std.testing.expectEqual(0, try uniqueWords(std.testing.allocator, ""));
    try std.testing.expectEqual(1, try uniqueWords(std.testing.allocator, "x  x x"));
}
