pub fn isSpace(c: u8) bool {
    return c == " ";
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expect(isSpace(' ')); try t.expect(!isSpace('a')); }
