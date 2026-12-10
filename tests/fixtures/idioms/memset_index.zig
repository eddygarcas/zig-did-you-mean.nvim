// expect: for (0..buf.len) |i| buf[i] = 7; => @memset(&buf, 7);
pub fn f() [5]u8 {
    var buf: [5]u8 = undefined;
    for (0..buf.len) |i| buf[i] = 7;
    return buf;
}
// ---- hidden
test {
    try @import("std").testing.expectEqual([5]u8{ 7, 7, 7, 7, 7 }, f());
}
