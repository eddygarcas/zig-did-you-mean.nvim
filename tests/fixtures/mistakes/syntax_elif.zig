pub fn sign(x: i32) i32 {
    if (x > 0) {
        return 1;
    } elif (x < 0) {
        return -1;
    }
    return 0;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(-1, sign(-3)); }
