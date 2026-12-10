const std = @import("std");
pub fn num(s: []const u8) u32 {
    return std.fmt.parseInt(u32, s, 10) catch (err) {
        return if (err == error.Overflow) 1 else 0;
    };
}
// ---- hidden from the model
test { try std.testing.expectEqual(0, num("x")); try std.testing.expectEqual(4, num("4")); }
