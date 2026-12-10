const std = @import("std");

pub fn csvSum(text: []const u8) !u32 {
    // goal: the text is numbers separated by commas, like "12,7,3": return their sum
}

test "csvSum" {
    try std.testing.expectEqual(22, try csvSum("12,7,3"));
    try std.testing.expectEqual(5, try csvSum("5"));
}
// ---- hidden from the model
test "csvSum more" {
    try std.testing.expectEqual(100, try csvSum("50,25,25"));
    try std.testing.expectEqual(0, try csvSum("0"));
}
