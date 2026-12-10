const std = @import("std");
pub fn last(list: *std.ArrayList(u8)) u8 {
    return list.pop();
}
// ---- hidden from the model
test { var b = [_]u8{ 1, 2 }; var l: std.ArrayList(u8) = .initBuffer(&b); l.items.len = 2; try std.testing.expectEqual(2, last(&l)); }
