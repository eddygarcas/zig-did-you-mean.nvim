pub fn name(x: u8) []const u8 {
    return switch (x) {
        1 => "one",
        default => "many",
    };
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expectEqualStrings("many", name(7)); }
