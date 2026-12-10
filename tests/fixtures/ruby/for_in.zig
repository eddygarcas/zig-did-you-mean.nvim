pub fn sum(items: []const i32) i32 {
    var total: i32 = 0;
    for item in items {
        total += item;
    }
    return total;
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(6, sum(&.{ 1, 2, 3 })); }
