pub fn double(x: i32) i32 {
    x * 2
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(8, double(4)); }
