pub fn half(n: u32) ?u32 {
    if (n % 2 != 0) return null;
    return Some(n / 2);
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(2, half(4).?); try t.expect(half(3) == null); }
