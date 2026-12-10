pub fn total(items: []const i32) i32 {
    return items.sum();
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(6, total(&.{ 1, 2, 3 })); }
