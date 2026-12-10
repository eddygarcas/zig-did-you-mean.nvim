pub fn shift(pos: u32, delta: i32) i64 {
    return pos + delta;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(-1, shift(2, -3)); }
