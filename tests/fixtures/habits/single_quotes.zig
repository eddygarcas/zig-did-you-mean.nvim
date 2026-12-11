pub fn word() []const u8 {
    return 'hello';
}
// ---- hidden from the model
test { try @import("std").testing.expectEqualStrings("hello", word()); }
