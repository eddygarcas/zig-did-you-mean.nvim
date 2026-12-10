pub fn isInt(comptime T: type) bool {
    return @typeInfo(T) == .Int;
}
pub const byte_is_int = isInt(u8);
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expect(byte_is_int); try t.expect(!isInt(f32)); }
