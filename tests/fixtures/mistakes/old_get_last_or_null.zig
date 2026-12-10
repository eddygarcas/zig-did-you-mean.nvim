const std = @import("std");
pub fn tail(list: std.ArrayList(u8)) ?u8 {
    return list.getLastOrNull();
}
// ---- hidden from the model
test { var s = [_]u8{ 1, 2 }; var l: std.ArrayList(u8) = .initBuffer(&s); l.appendAssumeCapacity(1); l.appendAssumeCapacity(2); try std.testing.expectEqual(2, tail(l).?); }
