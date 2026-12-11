pub fn countLines(text: []const u8, newlines: usize) usize {
    return newlines + (if (text.len > 0) 1 else 0);
}
// ---- hidden from the model
test { const t = @import("std").testing; try t.expectEqual(1, countLines("a", 0)); try t.expectEqual(0, countLines("", 0)); }
