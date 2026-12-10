pub fn total(n: usize) usize {
    var s: usize = 0;
    for i in 0..n {
        s += i;
    }
    return s;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(6, total(4)); }
