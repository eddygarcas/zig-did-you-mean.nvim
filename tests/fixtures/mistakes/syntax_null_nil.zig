pub fn orZero(x: ?u32) u32 {
    if (x == nil) return 0;
    return x.?;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(0, orZero(null)); try t.expectEqual(3, orZero(3)); }
