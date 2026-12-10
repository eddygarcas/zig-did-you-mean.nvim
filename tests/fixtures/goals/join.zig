const std = @import("std");

pub fn joinWords(gpa: std.mem.Allocator, words: []const []const u8) ![]u8 {
    // goal: join the words with ", " between them, like Ruby's words.join(", ")
}

test "joinWords" {
    const s = try joinWords(std.testing.allocator, &.{ "a", "b", "c" });
    defer std.testing.allocator.free(s);
    try std.testing.expectEqualStrings("a, b, c", s);
}
// ---- hidden from the model
test "joinWords more" {
    const t = try joinWords(std.testing.allocator, &.{"solo"}); defer std.testing.allocator.free(t); try std.testing.expectEqualStrings("solo", t);
}
