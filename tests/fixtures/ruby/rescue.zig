const std = @import("std");
pub fn portOr(s: []const u8) u16 {
    return std.fmt.parseInt(u16, s, 10) rescue 8080;
}
// ---- hidden from the model
test { const t = std.testing; try t.expectEqual(3000, portOr("3000")); try t.expectEqual(8080, portOr("x")); }
