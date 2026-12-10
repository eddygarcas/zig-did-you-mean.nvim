const std = @import("std");
pub fn note(n: u32) void {
    std.debug.warn("n={d}\n", .{n});
}
// ---- hidden from the model
test { note(1); }
