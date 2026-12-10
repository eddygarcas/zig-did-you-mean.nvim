const std = @import("std");
pub fn put(buf: *[4]u8, v: u32) void {
    std.mem.writeIntLittle(u32, buf, v);
}
// ---- hidden from the model
test { var b: [4]u8 = undefined; put(&b, 2); try std.testing.expectEqual(2, b[0]); }
