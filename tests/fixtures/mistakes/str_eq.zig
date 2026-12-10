const std = @import("std");
pub fn f(a: []const u8) bool {
    return a == "x";
}
// ---- hidden from the model
test {
    try std.testing.expect(f("x") and !f("y"));
}
