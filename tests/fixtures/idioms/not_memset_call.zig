// expect: nothing
var n: u8 = 0;
fn next() u8 {
    n += 1;
    return n;
}
pub fn f() [3]u8 {
    var buf: [3]u8 = undefined;
    for (&buf) |*b| b.* = next();
    return buf;
}
// ---- hidden
test {
    try @import("std").testing.expectEqual([3]u8{ 1, 2, 3 }, f());
}
