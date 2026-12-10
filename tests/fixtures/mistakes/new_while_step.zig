const std = @import("std");
pub fn f() u32 {
    var s: u32 = 0;
    var i: u32 = 0;
    while (i < 4; i += 1) s += i;
    return s;
}
// ---- hidden from the model
test {
    try std.testing.expect(f() == 6);
}
