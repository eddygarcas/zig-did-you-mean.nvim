var failures: u32 = 0;
pub fn fail() void {
    @setCold(true);
    failures += 1;
}
// ---- hidden from the model
const t = @import("std").testing;
test { fail(); try t.expectEqual(1, failures); }
