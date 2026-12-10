// expect: const a = [_]u8{ 7, 7, 7 }; => const a: [3]u8 = @splat(7);
pub fn f() [3]u8 {
    const a = [_]u8{ 7, 7, 7 };
    return a;
}
// ---- hidden
test {
    try @import("std").testing.expectEqual([3]u8{ 7, 7, 7 }, f());
}
