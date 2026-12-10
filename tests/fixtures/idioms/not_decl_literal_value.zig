// expect: nothing
const Cfg = struct { init: u32 = 3 };
const cfg: Cfg = .{};
pub fn f() u32 {
    const v = cfg.init;
    return v;
}
// ---- hidden
test {
    try @import("std").testing.expectEqual(3, f());
}
