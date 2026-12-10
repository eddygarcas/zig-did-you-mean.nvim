pub fn blank(s: []const u8) bool {
    return s.empty?;
}
// ---- hidden from the model
test { const t = @import("std").testing; try t.expect(blank("")); try t.expect(!blank("x")); }
