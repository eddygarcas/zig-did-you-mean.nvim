pub fn name(n: u8) []const u8 {
    switch (n) {
        case 1: return "one";
        else => return "many",
    }
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqualStrings("one", name(1)); try t.expectEqualStrings("many", name(5)); }
