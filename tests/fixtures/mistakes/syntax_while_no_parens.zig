pub fn total(n: u32) u32 {
    var i: u32 = 0;
    var s: u32 = 0;
    while i < n {
        s += i;
        i += 1;
    }
    return s;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(6, total(4)); }
