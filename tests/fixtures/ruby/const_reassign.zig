pub fn countEven(items: []const i32) i32 {
    const count = 0;
    for (items) |item| {
        if (@rem(item, 2) == 0) count += 1;
    }
    return count;
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(2, countEven(&.{ 1, 2, 3, 4 })); }
