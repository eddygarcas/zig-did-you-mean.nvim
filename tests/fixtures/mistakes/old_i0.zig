pub fn zero() i0 {
    return 0;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(0, zero()); }
