const std = @import("std");

pub fn fizzBuzz(gpa: std.mem.Allocator, n: u32) ![]u8 {
    // goal: "Fizz" if n divides by 3, "Buzz" by 5, "FizzBuzz" by both, otherwise the number as text
}

test "fizzBuzz" {
    const a = try fizzBuzz(std.testing.allocator, 9);
    defer std.testing.allocator.free(a);
    try std.testing.expectEqualStrings("Fizz", a);
    const b = try fizzBuzz(std.testing.allocator, 7);
    defer std.testing.allocator.free(b);
    try std.testing.expectEqualStrings("7", b);
}
// ---- hidden from the model
test "fizzBuzz more" {
    const a = try fizzBuzz(std.testing.allocator, 30); defer std.testing.allocator.free(a); try std.testing.expectEqualStrings("FizzBuzz", a);
    const b = try fizzBuzz(std.testing.allocator, 10); defer std.testing.allocator.free(b); try std.testing.expectEqualStrings("Buzz", b);
    const c = try fizzBuzz(std.testing.allocator, 101); defer std.testing.allocator.free(c); try std.testing.expectEqualStrings("101", c);
}
