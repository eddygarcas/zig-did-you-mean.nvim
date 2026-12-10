const std = @import("std");
pub fn isVowel(c: u8) bool {
    return c in "aeiou";
}
// ---- hidden from the model
test { try std.testing.expect(isVowel('e')); try std.testing.expect(!isVowel('z')); }
