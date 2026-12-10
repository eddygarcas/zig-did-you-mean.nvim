const std = @import("std");
pub fn f(xs: []const u32) u32 {
    var s: u32 = 0;
    for (x in xs) s += x;
    return s;
}
// ---- hidden from the model
test {
    try std.testing.expect(f(&.{1,2,3})==6);
}
