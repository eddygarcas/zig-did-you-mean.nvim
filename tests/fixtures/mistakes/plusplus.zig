const std = @import("std");
pub fn f() u32 {
    var i: u32 = 4;
    i++;
    return i;
}
// ---- hidden from the model
test {
    try std.testing.expect(f()==5);
}
