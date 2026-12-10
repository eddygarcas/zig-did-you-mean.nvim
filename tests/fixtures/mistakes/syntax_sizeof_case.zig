pub fn bytes() usize {
    return @sizeof(u64);
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(8, bytes()); }
