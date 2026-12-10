const std = @import("std");
fn g() !u32 { return 5; }
pub fn f() !u32 {
    const x: u32 = g();
    return x;
}
// ---- hidden from the model
test {
    try std.testing.expect((try f())==5);
}
