const std = @import("std");
pub fn three() !usize {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const a = gpa.allocator();
    const p = try a.alloc(u8, 3);
    defer a.free(p);
    return p.len;
}
// ---- hidden from the model
test { try std.testing.expectEqual(3, try three()); }
