const std = @import("std");
const P = struct { x: u32, y: u32 };
pub fn f() P {
    return P{ x: 1, y: 2 };
}
// ---- hidden from the model
test {
    try std.testing.expect(f().y == 2);
}
