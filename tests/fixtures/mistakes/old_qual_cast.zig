pub fn writable(s: []const u8) []u8 {
    return @qualCast([]u8, s);
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(2, writable("ab").len); }
