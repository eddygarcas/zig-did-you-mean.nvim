pub fn add(a, b) i32 {
    return a + b;
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(5, add(2, 3)); }
