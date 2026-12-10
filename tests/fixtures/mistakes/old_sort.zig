const std = @import("std");
pub fn order(items: []u32) void {
    std.sort.sort(u32, items, {}, std.sort.asc(u32));
}
// ---- hidden from the model
test {
    var a = [_]u32{ 3, 1, 2 };
    order(&a);
    try std.testing.expectEqualSlices(u32, &.{ 1, 2, 3 }, &a);
}
