var ran = false;
pub fn run() int {
    ran = true;
    return 0;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(0, run()); try t.expect(ran); }
