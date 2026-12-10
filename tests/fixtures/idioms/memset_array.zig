// expect: for (&buf) |*b| b.* = 0; => @memset(&buf, 0);
pub fn f() [4]u8 {
    var buf: [4]u8 = undefined;
    for (&buf) |*b| b.* = 0;
    return buf;
}
// ---- hidden
test {
    try @import("std").testing.expectEqual([4]u8{ 0, 0, 0, 0 }, f());
}
