const Color = enum { red, green };
pub fn warm(c: Color) bool {
    return switch (c) {
        red => true,
        .green => false,
    };
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expect(warm(.red)); try t.expect(!warm(.green)); }
