const std = @import("std");
pub fn hasWorld(s: []const u8) bool {
    return std.ascii.indexOfIgnoreCase(s, "world") != null;
}
// ---- hidden from the model
test { try std.testing.expect(hasWorld("Hello WORLD")); }
