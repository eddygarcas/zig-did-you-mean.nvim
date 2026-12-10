pub fn at(v: @Vector(4, u32), i: usize) u32 {
    return v[i];
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(3, at(.{ 1, 2, 3, 4 }, 2)); }
