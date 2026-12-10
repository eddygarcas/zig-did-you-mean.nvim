const std = @import("std");
pub fn f(a: bool, b: bool) u8 {
    if (a && b) return 1;
    return 0;
}
// ---- hidden from the model
test {
    try std.testing.expect(f(true,true)==1 and f(true,false)==0);
}
