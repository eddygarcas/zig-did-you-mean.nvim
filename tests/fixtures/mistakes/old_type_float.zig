pub fn Half() type {
    return @Type(.{ .float = .{ .bits = 16 } });
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expect(Half() == f16); }
