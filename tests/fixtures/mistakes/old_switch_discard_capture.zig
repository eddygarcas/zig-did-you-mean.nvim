const Shape = union(enum) { dot: void, line: u32 };
pub fn width(s: Shape) u32 {
    return switch (s) {
        .dot => |_| 0,
        .line => |n| n,
    };
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(4, width(.{ .line = 4 })); try t.expectEqual(0, width(.dot)); }
