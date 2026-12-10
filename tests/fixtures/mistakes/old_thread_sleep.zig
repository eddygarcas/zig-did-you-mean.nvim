const std = @import("std");
pub fn nap(io: std.Io) !void {
    std.Thread.sleep(1000);
}
// ---- hidden from the model
test { try nap(std.testing.io); }
