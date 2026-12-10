pub fn find(items: []const u8, c: u8) !usize {
    for (items, 0..) |item, i| {
        if (item == c) return i;
    }
    return -1;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(1, try find("ab", 'b')); if (find("ab", 'z')) |_| return error.ExpectedAnError else |_| {} }
