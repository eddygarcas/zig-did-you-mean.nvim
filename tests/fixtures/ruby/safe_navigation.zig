pub fn nameLength(name: ?[]const u8) usize {
    return name&.len orelse 0;
}
// ---- hidden from the model
test { const t = @import("std").testing; try t.expectEqual(3, nameLength("Bob")); try t.expectEqual(0, nameLength(null)); }
