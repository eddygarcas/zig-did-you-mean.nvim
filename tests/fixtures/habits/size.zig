pub fn isShort(name: []const u8) bool {
    return name.size < 4;
}
// ---- hidden from the model
test { try @import("std").testing.expect(isShort("Bob") and !isShort("Alice")); }
