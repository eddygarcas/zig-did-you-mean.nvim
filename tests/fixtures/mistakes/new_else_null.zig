const std = @import("std");
pub fn f(a: ?u32) u32 {
    return a ?? 9;
}
// ---- hidden from the model
test {
    try std.testing.expect(f(null) == 9 and f(1) == 1);
}
