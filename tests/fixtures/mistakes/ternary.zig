const std = @import("std");
pub fn f(a: bool) u8 {
    const r: u8 = a ? 1 : 2;
    return r;
}
// ---- hidden from the model
test {
    try std.testing.expect(f(true)==1 and f(false)==2);
}
