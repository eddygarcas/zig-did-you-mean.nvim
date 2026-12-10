pub fn count() u32 {
    let mut n: u32 = 0;
    n += 3;
    return n;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(3, count()); }
