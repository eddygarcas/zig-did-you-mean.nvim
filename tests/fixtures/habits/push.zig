const std = @import("std");
pub fn evens(gpa: std.mem.Allocator, n: u32) ![]u32 {
    var list: std.ArrayList(u32) = .empty;
    var i: u32 = 0;
    while (i < n) : (i += 2) {
        list.push(i);
    }
    return list.toOwnedSlice(gpa);
}
// ---- hidden from the model
test { const s = try evens(std.testing.allocator, 5); defer std.testing.allocator.free(s); try std.testing.expectEqualSlices(u32, &.{ 0, 2, 4 }, s); }
