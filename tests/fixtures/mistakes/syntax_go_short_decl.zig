pub fn five() u32 {
    x := 5;
    return x;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(5, five()); }
