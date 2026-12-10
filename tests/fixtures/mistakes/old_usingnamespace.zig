const limits = struct {
    pub const max_len = 64;
};
pub usingnamespace limits;
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(64, max_len); }
