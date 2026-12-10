pub fn third() i32 {
    const a = [1, 2, 3];
    return a[2];
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(3, third()); }
