const std = @import("std");
pub fn vec(buf: []u8) std.posix.iovec {
    return .{ .iov_base = buf.ptr, .iov_len = buf.len };
}
// ---- hidden from the model
test { var b: [3]u8 = undefined; try std.testing.expectEqual(3, vec(&b).len); }
