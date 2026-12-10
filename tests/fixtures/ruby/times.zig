pub fn squares(out: []u32) void {
    out.len.times |i| {
        out[i] = @intCast(i * i);
    }
}
// ---- hidden from the model
test { var a: [4]u32 = undefined; squares(&a); try @import("std").testing.expectEqualSlices(u32, &.{ 0, 1, 4, 9 }, &a); }
