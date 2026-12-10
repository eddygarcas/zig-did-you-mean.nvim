pub fn total(items: []const u32) u32 {
    var sum: u32 = 0;
    for (items) |item| {
        const sum = item * 2;
        _ = sum;
    }
    return sum;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(6, total(&.{ 1, 2 })); }
