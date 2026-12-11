pub fn nameOr(name: ?[]const u8) []const u8 {
    if (name) return name;
    return "anonymous";
}
// ---- hidden from the model
test { const t = @import("std").testing; try t.expectEqualStrings("Bob", nameOr("Bob")); try t.expectEqualStrings("anonymous", nameOr(null)); }
