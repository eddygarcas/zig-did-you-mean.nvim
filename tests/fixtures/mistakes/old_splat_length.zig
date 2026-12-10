pub fn fours() @Vector(4, u8) {
    return @splat(4, @as(u8, 4));
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(4, fours()[2]); }
