pub fn size(items: []const u8) usize {
    return len(items);
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(2, size("ab")); }
