pub fn zeros() u32 {
    var counts: u32[4] = .{ 0, 0, 0, 0 };
    counts[1] += 2;
    return counts[1];
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(2, zeros()); }
