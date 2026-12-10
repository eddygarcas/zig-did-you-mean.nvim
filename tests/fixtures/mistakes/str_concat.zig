const std = @import("std");
pub fn f() []const u8 {
    const a = "foo" + "bar";
    return a;
}
// ---- hidden from the model
test {
    try std.testing.expectEqualStrings("foobar",f());
}
