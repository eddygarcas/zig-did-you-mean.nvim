const std = @import("std");
pub fn fail() noreturn {
    std.os.abort();
}
// ---- hidden from the model
test { _ = &fail; }
