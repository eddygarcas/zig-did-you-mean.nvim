const std = @import("std");
pub fn isDebug(mode: std.builtin.Mode) bool {
    return mode == .Debug;
}
// ---- hidden from the model
test { try std.testing.expect(isDebug(.debug)); try std.testing.expect(!isDebug(.safe)); }
