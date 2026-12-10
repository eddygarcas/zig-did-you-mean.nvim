pub fn withDefault(x: ?i32) i32 {
    var value = x;
    value ||= 10;
    return value.?;
}
// ---- hidden from the model
test { const t = @import("std").testing; try t.expectEqual(3, withDefault(3)); try t.expectEqual(10, withDefault(null)); }
