const std = @import(std);
pub fn same(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}
// ---- hidden from the model
test { try std.testing.expect(same("a", "a")); }
