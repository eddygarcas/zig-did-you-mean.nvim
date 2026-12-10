const Node = struct { value: u32 };
pub fn get(n: *const Node) u32 {
    return n->value;
}
// ---- hidden from the model
const t = @import("std").testing;
test { const n: Node = .{ .value = 3 }; try t.expectEqual(3, get(&n)); }
