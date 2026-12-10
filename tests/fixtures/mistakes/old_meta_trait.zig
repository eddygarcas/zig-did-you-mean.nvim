const std = @import("std");
pub fn isNumber(comptime T: type) bool {
    return std.meta.trait.isIntegral(T);
}
pub const byte_is_number = isNumber(u8);
// ---- hidden from the model
test { try std.testing.expect(isNumber(u8)); try std.testing.expect(!isNumber(f32)); }
