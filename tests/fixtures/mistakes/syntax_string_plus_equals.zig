const std = @import("std");
pub fn greet(gpa: std.mem.Allocator, name: []const u8) ![]u8 {
    var s: []u8 = try gpa.dupe(u8, "hi ");
    s += name;
    return s;
}
// ---- hidden from the model
test { const s = try greet(std.heap.page_allocator, "zig"); try std.testing.expectEqualStrings("hi zig", s); }
