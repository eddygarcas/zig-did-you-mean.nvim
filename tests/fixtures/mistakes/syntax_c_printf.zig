const std = @import("std");
pub fn show(x: u32) void {
    std.debug.printf("value %d\n", x);
}
// ---- hidden from the model
test { show(1); }
