pub fn widen(x: u8) u32 {
    const y = @as(x, u32);
    return y + 1;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(256, widen(255)); }
