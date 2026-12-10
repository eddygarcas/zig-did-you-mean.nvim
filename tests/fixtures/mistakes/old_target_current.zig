const std = @import("std");
pub fn is64() bool {
    return std.Target.current.ptrBitWidth() == 64;
}
// ---- hidden from the model
test { try std.testing.expectEqual(@sizeOf(usize) == 8, is64()); }
