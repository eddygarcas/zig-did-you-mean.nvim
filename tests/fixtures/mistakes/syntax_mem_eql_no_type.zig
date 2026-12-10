const std = @import("std");
pub fn isYes(s: []const u8) bool {
    return std.mem.eql(s, "yes");
}
// ---- hidden from the model
test { try std.testing.expect(isYes("yes")); try std.testing.expect(!isYes("no")); }
