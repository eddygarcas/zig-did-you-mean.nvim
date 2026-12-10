pub fn count(items: []const i32) usize {
    return items.length;
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(3, count(&.{ 1, 2, 3 })); }
