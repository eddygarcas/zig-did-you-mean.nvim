const std = @import("std");
pub fn joined(gpa: std.mem.Allocator, a: []const u8, b: []const u8) !usize {
    var sf = std.heap.stackFallback(64, gpa);
    const s = try std.mem.concat(sf.get(), u8, &.{ a, b });
    return s.len;
}
// ---- hidden from the model
test { try std.testing.expectEqual(4, try joined(std.testing.allocator, "ab", "cd")); }
