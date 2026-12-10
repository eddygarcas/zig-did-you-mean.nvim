const std = @import("std");
pub fn pathBuffer() [std.fs.MAX_PATH_BYTES]u8 {
    return undefined;
}
// ---- hidden from the model
test { try std.testing.expect(pathBuffer().len > 255); }
