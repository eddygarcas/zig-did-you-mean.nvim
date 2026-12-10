const std = @import("std");
pub fn f() [10]u8 {
    const a = [_]u8{7} ** 10;
    return a;
}
// ---- hidden from the model
test {
    const r=f(); try std.testing.expect(r[9]==7);
}
