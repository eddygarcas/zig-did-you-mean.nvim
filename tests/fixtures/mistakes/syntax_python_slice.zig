pub fn rest(s: []const u8) []const u8 {
    return s[1:];
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqualStrings("bc", rest("abc")); }
