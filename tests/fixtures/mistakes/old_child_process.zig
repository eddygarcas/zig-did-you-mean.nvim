const std = @import("std");
pub const Proc = std.ChildProcess;
pub fn name() []const u8 {
    return @typeName(Proc);
}
// ---- hidden from the model
test { try std.testing.expect(name().len > 0); }
