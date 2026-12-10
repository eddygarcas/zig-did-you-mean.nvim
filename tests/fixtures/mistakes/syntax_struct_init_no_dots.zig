const Point = struct { x: i32, y: i32 };
pub fn origin() Point {
    return Point{ x: 0, y: 1 };
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(1, origin().y); }
