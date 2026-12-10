const std = @import("std");
pub fn checksum(data: []const u8) u32 {
    return std.hash.crc.Crc32WithPoly(.Castagnoli).hash(data);
}
// ---- hidden from the model
test { try std.testing.expectEqual(0xe3069283, checksum("123456789")); }
