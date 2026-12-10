pub fn initial() u8 {
    const c: char = 'z';
    return c;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual('z', initial()); }
