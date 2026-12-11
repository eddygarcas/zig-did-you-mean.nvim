pub fn orZero(x: ?i32) i32 {
    if (x.nil?) return 0;
    return x.?;
}
// ---- hidden from the model
test { try @import("std").testing.expect(orZero(null) == 0 and orZero(7) == 7); }
