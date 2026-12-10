pub fn area(w: i32, h: i32) i32 {
    const a = w * h
    return a;
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(6, area(2, 3)); }
