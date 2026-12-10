pub fn address(p: *const u32) usize {
    return @ptrToInt(p);
}
// ---- hidden from the model
const t = @import("std").testing;
test { const x: u32 = 1; try t.expect(address(&x) != 0); }
