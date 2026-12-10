const std = @import("std");
pub fn f() u32 {
    var x: u32 = 5;
    return x;
}
// ---- hidden from the model
test {
    try std.testing.expect(f() == 5);
}
