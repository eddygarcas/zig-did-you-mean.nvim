pub fn product(a: u32, b: u32) ?u32 {
    var r: u32 = undefined;
    if (@mulWithOverflow(u32, a, b, &r)) return null;
    return r;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(6, product(2, 3).?); try t.expectEqual(null, product(1 << 20, 1 << 20)); }
