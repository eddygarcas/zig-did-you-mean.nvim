pub fn size(s: []const u8) usize {
    return s.len();
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(3, size("abc")); }
