const std = @import("std");
pub fn f() [8]u8 {
    var init: [8]u8 = undefined;
    init = [_]u8{"0"} ** init.len;
    return init;
}
// ---- hidden from the model
test {
    const r=f(); try std.testing.expect(r[0]=='0' and r[7]=='0');
}
