const std = @import("std");
pub fn f(a: bool) bool {
    return not a;
}
// ---- hidden from the model
test {
    try std.testing.expect(f(false) and !f(true));
}
