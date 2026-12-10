const std = @import("std");

const Point = struct {
    x: i32,
    y: i32,

    pub fn distance(self: Point, other: Point) u32 {
        // goal: the Manhattan distance: how far apart x is plus how far apart y is
    }
};

test "distance" {
    const a = Point{ .x = 1, .y = 2 };
    try std.testing.expectEqual(7, a.distance(.{ .x = 4, .y = -2 }));
}
// ---- hidden from the model
test "distance more" {
    const a = Point{ .x = 0, .y = 0 };
    try std.testing.expectEqual(0, a.distance(a));
    try std.testing.expectEqual(10, a.distance(.{ .x = -5, .y = 5 }));
}
