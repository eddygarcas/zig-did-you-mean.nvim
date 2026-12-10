const std = @import("std");
pub fn size(a: i32) !u32 {
    return @intCast(try std.math.absInt(a));
}
// ---- hidden from the model
test { try std.testing.expectEqual(5, try size(-5)); }
