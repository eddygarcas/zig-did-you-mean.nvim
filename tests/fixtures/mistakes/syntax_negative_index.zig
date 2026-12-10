pub fn last(s: []const u8) u8 {
    return s[-1];
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual('c', last("abc")); }
