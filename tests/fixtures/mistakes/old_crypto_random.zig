const std = @import("std");
pub fn token(io: std.Io) u64 {
    return std.crypto.random.int(u64);
}
// ---- hidden from the model
test { _ = token(std.testing.io); }
