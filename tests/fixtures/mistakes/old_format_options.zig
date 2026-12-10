const std = @import("std");
pub fn defaults() std.fmt.FormatOptions {
    return .{};
}
// ---- hidden from the model
test { try std.testing.expectEqual(null, defaults().width); }
