pub fn find(items: []const i32, wanted: i32) ?usize {
    for (items, 0..) |item, i| {
        if (item == wanted) return i;
    }
    return nil;
}
// ---- hidden from the model
test { try @import("std").testing.expect(find(&.{ 4, 5 }, 5).? == 1 and find(&.{4}, 9) == null); }
