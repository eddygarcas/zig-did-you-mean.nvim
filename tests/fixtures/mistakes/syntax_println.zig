const std = @import("std");
pub fn hello() void {
    std.debug.println("hello");
}
// ---- hidden from the model
test { hello(); }
