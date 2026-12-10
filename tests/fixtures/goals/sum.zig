const std = @import("std");

pub fn sum(numbers: []const i64) i64 {
    // goal: add up all the numbers
}

test "sum" {
    try std.testing.expectEqual(6, sum(&.{ 1, 2, 3 }));
    try std.testing.expectEqual(0, sum(&.{}));
}
// ---- hidden from the model
test "sum more" {
    try std.testing.expectEqual(-2, sum(&.{ 5, -7 }));
    try std.testing.expectEqual(42, sum(&.{42}));
}
