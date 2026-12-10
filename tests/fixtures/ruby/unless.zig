pub fn safeDiv(a: i32, b: i32) i32 {
    unless (b == 0) {
        return @divTrunc(a, b);
    }
    return 0;
}
// ---- hidden from the model
test { try @import("std").testing.expect(safeDiv(7, 2) == 3 and safeDiv(1, 0) == 0); }
