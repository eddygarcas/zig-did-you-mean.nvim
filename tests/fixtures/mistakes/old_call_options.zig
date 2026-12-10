fn twice(x: u32) u32 {
    return x * 2;
}
pub fn run() u32 {
    return @call(.{}, twice, .{4});
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(8, run()); }
