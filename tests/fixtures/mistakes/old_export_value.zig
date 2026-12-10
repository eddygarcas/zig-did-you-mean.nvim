fn zigDouble(x: c_int) callconv(.c) c_int {
    return x * 2;
}
comptime {
    @export(zigDouble, .{ .name = "zig_double" });
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(4, zigDouble(2)); }
