const std = @import("std");
pub fn flags() std.bit_set.IntegerBitSet(8) {
    var set = std.bit_set.IntegerBitSet(8).initEmpty();
    set.set(3);
    return set;
}
// ---- hidden from the model
test { try std.testing.expect(flags().isSet(3)); }
