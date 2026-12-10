const E = enum(u8) { a, b };
pub fn code(e: E) u8 {
    return @enumToInt(e);
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(1, code(.b)); }
