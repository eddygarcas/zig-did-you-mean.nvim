const std = @import("std");

pub fn digitSum(n: u32) u32 {
    // goal: add up the digits of the number, like Ruby's n.digits.sum
}

test "digitSum" {
    try std.testing.expectEqual(6, digitSum(123));
}
// ---- hidden from the model
test "digitSum more" {
    try std.testing.expectEqual(0, digitSum(0));
    try std.testing.expectEqual(1, digitSum(1000));
    try std.testing.expectEqual(36, digitSum(9999));
}
