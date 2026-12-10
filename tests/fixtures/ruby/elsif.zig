pub fn sign(x: i32) i32 {
    if (x > 0) {
        return 1;
    } elsif (x < 0) {
        return -1;
    }
    return 0;
}
// ---- hidden from the model
test { try @import("std").testing.expect(sign(5) == 1 and sign(-2) == -1 and sign(0) == 0); }
