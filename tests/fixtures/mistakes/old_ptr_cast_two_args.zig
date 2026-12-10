pub fn asWord(p: *anyopaque) *u32 {
    return @ptrCast(*u32, @alignCast(4, p));
}
// ---- hidden from the model
test { var x: u32 = 5; try @import("std").testing.expectEqual(5, asWord(&x).*); }
