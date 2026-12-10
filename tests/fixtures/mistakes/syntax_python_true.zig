pub fn yes() bool {
    return True;
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expect(yes()); }
