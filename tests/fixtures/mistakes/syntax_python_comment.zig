pub fn one() u32 {
    # the first one
    return 1;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(1, one()); }
