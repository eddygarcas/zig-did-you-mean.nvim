export fn zig_add(a: c_int, b: c_int) callconv(.C) c_int {
    return a + b;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(3, zig_add(1, 2)); }
