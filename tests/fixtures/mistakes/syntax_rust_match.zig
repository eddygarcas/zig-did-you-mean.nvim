pub fn grade(n: u8) u8 {
    return match n {
        1 => 10,
        _ => 0,
    };
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(10, grade(1)); try t.expectEqual(0, grade(2)); }
