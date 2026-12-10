const std = @import("std");
pub fn f() [100]u8 {
    var intro: [100]u8 = .{"0" ** intro.len};
    _ = &intro;
    return intro;
}
// ---- hidden from the model
test {
    const r=f(); try std.testing.expect(r[0]=='0' and r[99]=='0');
}
