// expect: const p: Point = Point{ .x = 1, .y = 2 }; => const p: Point = .{ .x = 1, .y = 2 };
const Point = struct { x: i32, y: i32 };
pub fn f() i32 {
    const p: Point = Point{ .x = 1, .y = 2 };
    return p.x + p.y;
}
// ---- hidden
test {
    try @import("std").testing.expectEqual(3, f());
}
