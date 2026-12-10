pub const Rect = struct {
    w: u32,
    h: u32,
    pub fn area() u32 {
        return self.w * self.h;
    }
};
// ---- hidden from the model
const t = @import("std").testing;
test { const r: Rect = .{ .w = 2, .h = 3 }; try t.expectEqual(6, r.area()); }
