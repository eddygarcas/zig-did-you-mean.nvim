// expect: nothing
fn unused() [3]u8 {
    const a = [_]u8{ 7, 7, 7 };
    return a;
}
pub fn f() u8 {
    return 1;
}
// ---- hidden
test {
    try @import("std").testing.expectEqual(1, f());
}
