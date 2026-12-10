pub fn Uint(comptime bits: u16) type {
    return @Type(.{ .Int = .{ .signedness = .unsigned, .bits = bits } });
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(u12, Uint(12)); }
