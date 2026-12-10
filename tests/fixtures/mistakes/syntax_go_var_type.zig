pub fn five() u32 {
    var x u32 = 5;
    x += 0;
    return x;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(5, five()); }
