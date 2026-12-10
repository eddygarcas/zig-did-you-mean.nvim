pub fn first(name: string) u8 {
    return name[0];
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual('z', first("zig")); }
