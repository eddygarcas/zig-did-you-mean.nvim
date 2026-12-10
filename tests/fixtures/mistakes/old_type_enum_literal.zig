pub fn Literal() type {
    return @Type(.enum_literal);
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expect(Literal() == @TypeOf(.a)); }
