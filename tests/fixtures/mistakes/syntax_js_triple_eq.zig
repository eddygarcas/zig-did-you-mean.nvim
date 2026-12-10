pub fn isZero(n: u32) bool {
    return n === 0;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expect(isZero(0)); }
