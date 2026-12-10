const std = @import("std");
pub fn roll(seed: u64) u8 {
    var prng = std.rand.DefaultPrng.init(seed);
    return prng.random().intRangeAtMost(u8, 1, 6);
}
// ---- hidden from the model
test { const r = roll(3); try std.testing.expect(r >= 1 and r <= 6); }
