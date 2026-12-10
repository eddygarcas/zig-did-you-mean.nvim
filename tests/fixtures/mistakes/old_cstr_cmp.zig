const std = @import("std");
pub fn same(a: [*:0]const u8, b: [*:0]const u8) bool {
    return std.cstr.cmp(a, b) == 0;
}
// ---- hidden from the model
test { try std.testing.expect(same("ab", "ab")); try std.testing.expect(!same("ab", "ac")); }
