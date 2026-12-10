// expect: return Point{ .x = 1, .y = 2 }; => return .{ .x = 1, .y = 2 };
const Point = struct { x: i32, y: i32 };
pub fn f() Point {
    return Point{ .x = 1, .y = 2 };
}
// ---- hidden
test {
    try @import("std").testing.expectEqual(2, f().y);
}
