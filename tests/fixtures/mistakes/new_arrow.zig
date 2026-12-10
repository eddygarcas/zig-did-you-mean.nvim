const std = @import("std");
const P = struct { x: u32 };
pub fn f(p: *const P) u32 {
    return p->x;
}
// ---- hidden from the model
test {
    const p: P = .{ .x = 4 }; try std.testing.expect(f(&p) == 4);
}
