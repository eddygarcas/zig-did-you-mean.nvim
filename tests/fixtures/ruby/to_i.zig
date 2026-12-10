pub fn parse(s: []const u8) !i32 {
    return s.to_i;
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(42, try parse("42")); }
