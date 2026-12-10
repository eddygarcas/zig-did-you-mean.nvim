pub fn twice(x: i32) i32 {
    var y: int = x;
    y *= 2;
    return y;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(-8, twice(-4)); }
