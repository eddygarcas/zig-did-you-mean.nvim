const std = @import("std");
pub fn pause(io: std.Io) !void {
    std.time.sleep(1000);
}
// ---- hidden from the model
test { try pause(std.testing.io); }
