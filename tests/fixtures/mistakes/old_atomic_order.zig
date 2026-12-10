var hits: u32 = 0;
pub fn read() u32 {
    return @atomicLoad(u32, &hits, .SeqCst);
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(0, read()); }
