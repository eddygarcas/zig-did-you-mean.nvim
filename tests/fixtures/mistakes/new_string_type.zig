const std = @import("std");
pub fn f() usize {
    const s: string = "abc";
    return s.len;
}
// ---- hidden from the model
test {
    try std.testing.expect(f() == 3);
}
