pub fn none() ?*u32 {
    return NULL;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expect(none() == null); }
