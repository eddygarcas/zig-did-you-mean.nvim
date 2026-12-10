pub fn next(x: ?u32) u32 {
    if (x != null) return x + 1;
    return 0;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(5, next(4)); try t.expectEqual(0, next(null)); }
