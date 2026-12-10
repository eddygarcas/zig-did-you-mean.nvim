// expect: nothing
pub fn f() [3]u8 {
    const a = [_]u8{ 7, 7, 8 };
    return a;
}
// ---- hidden
test {
    try @import("std").testing.expectEqual([3]u8{ 7, 7, 8 }, f());
}
