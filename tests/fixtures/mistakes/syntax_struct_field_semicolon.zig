pub const Point = struct {
    x: i32;
    y: i32,
};
// ---- hidden from the model
const t = @import("std").testing;
test { const p: Point = .{ .x = 1, .y = 2 }; try t.expectEqual(3, p.x + p.y); }
