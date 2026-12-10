const std = @import("std");
pub fn f(a: ?u32) u32 {
    const b: u32 = a;
    return b;
}
// ---- hidden from the model
test {
    try std.testing.expect(f(3)==3);
}
