pub fn widen(x: u8) u32 {
    const y = x as u32;
    return y * 300;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(600, widen(2)); }
