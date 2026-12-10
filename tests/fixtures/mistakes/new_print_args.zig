const std = @import("std");
pub fn f(x: u32) u32 {
    std.debug.print("{d}\n", x);
    return x;
}
// ---- hidden from the model
test {
    try std.testing.expect(f(3) == 3);
}
