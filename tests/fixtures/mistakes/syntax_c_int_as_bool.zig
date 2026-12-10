pub fn empty(n: u32) bool {
    if (!n) return true;
    return false;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expect(empty(0)); try t.expect(!empty(3)); }
