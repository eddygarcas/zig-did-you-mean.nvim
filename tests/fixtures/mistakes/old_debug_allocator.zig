const std = @import("std");
pub fn f() !usize {
    var da: std.heap.DebugAllocator(.{}) = .init;
    defer _ = da.deinit();
    const gpa = da.allocator();
    const p = try gpa.alloc(u8, 3);
    defer gpa.free(p);
    return p.len;
}
// ---- hidden from the model
test {
    try std.testing.expectEqual(3, try f());
}
