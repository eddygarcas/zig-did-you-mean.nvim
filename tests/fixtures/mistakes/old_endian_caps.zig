const std = @import("std");
pub fn put(buf: *[4]u8, v: u32) void {
    std.mem.writeInt(u32, buf, v, .Little);
}
// ---- hidden from the model
test { var b: [4]u8 = undefined; put(&b, 1); try std.testing.expectEqual(1, b[0]); }
