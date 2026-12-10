// expect: nothing
pub fn f() [3]usize {
    var buf: [3]usize = undefined;
    for (0..buf.len) |i| buf[i] = i;
    return buf;
}
// ---- hidden
test {
    try @import("std").testing.expectEqual([3]usize{ 0, 1, 2 }, f());
}
