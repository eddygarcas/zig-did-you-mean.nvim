pub fn count(a: bool, b: bool) u8 {
    return @boolToInt(a) + @boolToInt(b);
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(1, count(true, false)); }
