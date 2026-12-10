var hits: u32 = 0;
pub fn hit() {
    hits += 1;
}
// ---- hidden from the model
const t = @import("std").testing;
test { hit(); try t.expectEqual(1, hits); }
