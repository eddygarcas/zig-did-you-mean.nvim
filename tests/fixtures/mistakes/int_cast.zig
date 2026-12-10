const std = @import("std");
pub fn f(a: u64) u8 {
    const b: u8 = @intCast(u8, a);
    return b;
}
// ---- hidden from the model
test {
    try std.testing.expect(f(3)==3);
}
