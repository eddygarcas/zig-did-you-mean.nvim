const std = @import("std");
pub fn letter(c: u8) bool {
    return std.ascii.isAlpha(c);
}
// ---- hidden from the model
test { try std.testing.expect(letter('q')); try std.testing.expect(!letter('1')); }
