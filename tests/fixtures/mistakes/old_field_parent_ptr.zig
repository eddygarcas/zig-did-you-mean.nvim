const Pair = struct { a: u32, b: u32 };
pub fn owner(p: *u32) *Pair {
    return @fieldParentPtr(Pair, "b", p);
}
// ---- hidden from the model
const t = @import("std").testing;
test { var x: Pair = .{ .a = 1, .b = 2 }; try t.expectEqual(1, owner(&x.b).a); }
