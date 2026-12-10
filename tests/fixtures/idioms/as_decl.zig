// expect: const n = @as(u32, 5); => const n: u32 = 5;
pub fn f() u32 {
    const n = @as(u32, 5);
    return n * 2;
}
// ---- hidden
test {
    try @import("std").testing.expectEqual(10, f());
}
