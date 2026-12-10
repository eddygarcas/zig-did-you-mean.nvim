pub fn weighted(items: []const u32) usize {
    var s: usize = 0;
    for (items) |item, i| s += item * i;
    return s;
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(8, weighted(&.{ 5, 2, 3 })); }
