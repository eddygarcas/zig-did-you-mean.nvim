pub fn three() u32 {
    const x = 3
    return x;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(3, three()); }
