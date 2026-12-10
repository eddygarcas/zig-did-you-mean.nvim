const std = @import("std");

pub fn largest(numbers: []const i32) ?i32 {
    // goal: the largest number, or null when there are none, like Ruby's numbers.max
}

test "largest" {
    try std.testing.expectEqual(@as(?i32, 9), largest(&.{ 3, 9, 4 }));
    try std.testing.expectEqual(@as(?i32, null), largest(&.{}));
}
// ---- hidden from the model
test "largest more" {
    try std.testing.expectEqual(@as(?i32, -2), largest(&.{ -5, -2, -9 }));
    try std.testing.expectEqual(@as(?i32, 7), largest(&.{7}));
}
