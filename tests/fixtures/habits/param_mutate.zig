pub fn countdown(n: u32) u32 {
    var steps: u32 = 0;
    while (n > 0) {
        n -= 1;
        steps += 1;
    }
    return steps;
}
// ---- hidden from the model
test { try @import("std").testing.expectEqual(3, countdown(3)); }
