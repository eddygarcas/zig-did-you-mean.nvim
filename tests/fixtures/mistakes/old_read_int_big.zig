const std = @import("std");
pub fn word(buf: *const [4]u8) u32 {
    return std.mem.readIntBig(u32, buf);
}
// ---- hidden from the model
test { try std.testing.expectEqual(1, word(&.{ 0, 0, 0, 1 })); }
