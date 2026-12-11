pub fn isAdmin(role: []const u8) bool {
    return role == "admin";
}
// ---- hidden from the model
test { const t = @import("std").testing; try t.expect(isAdmin("admin")); try t.expect(!isAdmin("guest")); }
