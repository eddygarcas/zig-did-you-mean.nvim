const std = @import("std");
const Point = struct { x: i32, y: i32 };
pub fn fieldCount() usize {
    return std.meta.fieldNames(Point).len;
}
// ---- hidden from the model
test { try std.testing.expectEqual(2, fieldCount()); }
