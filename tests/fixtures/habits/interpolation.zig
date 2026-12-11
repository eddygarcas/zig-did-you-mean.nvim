const std = @import("std");
pub fn greeting(gpa: std.mem.Allocator, name: []const u8) ![]u8 {
    return "Hello, #{name}!";
}
// ---- hidden from the model
test { const s = try greeting(std.testing.allocator, "Bob"); defer std.testing.allocator.free(s); try std.testing.expectEqualStrings("Hello, Bob!", s); }
