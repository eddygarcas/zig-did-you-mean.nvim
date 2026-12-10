pub fn set(p: *i32) void {
    *p = 5;
}
// ---- hidden from the model
const t = @import("std").testing;
test { var x: i32 = 0; set(&x); try t.expectEqual(5, x); }
