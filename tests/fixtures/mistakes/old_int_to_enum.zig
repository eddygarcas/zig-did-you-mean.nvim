const Color = enum(u8) { red, green };
pub fn color(n: u8) Color {
    return @intToEnum(Color, n);
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(Color.green, color(1)); }
