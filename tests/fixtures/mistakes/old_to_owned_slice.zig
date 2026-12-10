const std = @import("std");
pub fn digits(gpa: std.mem.Allocator) ![]u8 {
    var list: std.ArrayList(u8) = .empty;
    errdefer list.deinit(gpa);
    try list.append(gpa, '1');
    return list.toOwnedSlice();
}
// ---- hidden from the model
test { const d = try digits(std.testing.allocator); defer std.testing.allocator.free(d); try std.testing.expectEqualStrings("1", d); }
