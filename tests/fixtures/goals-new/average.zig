const std = @import("std");

pub fn average(numbers: []const f64) f64 {
    // goal: the average of the numbers, or 0 when there are none
}

test "average" {
    try std.testing.expectEqual(2.5, average(&.{ 1, 2, 3, 4 }));
    try std.testing.expectEqual(0, average(&.{}));
}
// ---- hidden from the model
test "average more" {
    try std.testing.expectEqual(5, average(&.{5}));
    try std.testing.expectEqual(-1, average(&.{ -2, 0 }));
}
