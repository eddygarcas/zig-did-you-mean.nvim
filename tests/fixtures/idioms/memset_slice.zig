// expect: for (s) |*c| c.* = 'x'; => @memset(s, 'x');
pub fn f(s: []u8) void {
    for (s) |*c| c.* = 'x';
}
// ---- hidden
test {
    var b: [3]u8 = undefined;
    f(&b);
    try @import("std").testing.expectEqualStrings("xxx", &b);
}
