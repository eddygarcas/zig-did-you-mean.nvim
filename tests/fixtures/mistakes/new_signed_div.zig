const std = @import("std");
pub fn f(a: i32, b: i32) i32 {
    return a / b;
}
// ---- hidden from the model
test {
    try std.testing.expect(f(7, 2) == 3);
}
