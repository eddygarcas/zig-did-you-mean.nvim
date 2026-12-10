const std = @import("std");
pub fn f(a: bool, b: bool) u8 {
    if (a || b) return 1;
    return 0;
}
// ---- hidden from the model
test {
    try std.testing.expect(f(false,true)==1 and f(false,false)==0);
}
