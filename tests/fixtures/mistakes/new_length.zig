const std = @import("std");
pub fn f(xs: []const u8) usize {
    return xs.length;
}
// ---- hidden from the model
test {
    try std.testing.expect(f("abc") == 3);
}
