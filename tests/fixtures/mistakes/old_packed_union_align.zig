pub const Word = packed union {
    raw: u32 align(4),
    half: u32,
};
// ---- hidden from the model
const t = @import("std").testing;
test { const w: Word = .{ .raw = 5 }; try t.expectEqual(5, w.half); }
