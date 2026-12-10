pub fn big() f32 {
    const val: f32 = 123_456_789;
    return val;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expect(big() > 1.2e8); }
