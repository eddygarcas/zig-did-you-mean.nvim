const std = @import("std");
pub fn pages(n: usize) usize {
    return n * std.mem.page_size;
}
// ---- hidden from the model
test { try std.testing.expect(pages(1) >= 4096); }
