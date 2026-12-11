pub const Color = enum { red, green };
pub fn stop() Color {
    return :red;
}
// ---- hidden from the model
test { try @import("std").testing.expect(stop() == .red); }
