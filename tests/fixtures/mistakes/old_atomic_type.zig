const std = @import("std");
pub fn counter() u32 {
    var c = std.atomic.Atomic(u32).init(1);
    _ = c.fetchAdd(1, .monotonic);
    return c.load(.monotonic);
}
// ---- hidden from the model
test { try std.testing.expectEqual(2, counter()); }
