pub fn average(total: i32, count: i32) f64 {
    return total / count.to_f;
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(2.5, average(5, 2)); }
