// expect: const b: u8 = @as(u8, @intCast(x)); => const b: u8 = @intCast(x);
pub fn f(x: u32) u8 {
    const b: u8 = @as(u8, @intCast(x));
    return b;
}
// ---- hidden
test {
    try @import("std").testing.expectEqual(200, f(200));
}
