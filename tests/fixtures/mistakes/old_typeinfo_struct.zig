pub fn fieldCount(comptime T: type) usize {
    return @typeInfo(T).Struct.fields.len;
}
pub const pair_fields = fieldCount(struct { a: u8, b: u8 });
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqual(2, pair_fields); }
