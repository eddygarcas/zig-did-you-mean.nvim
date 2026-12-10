const std = @import("std");
pub fn quit(code: u8) noreturn {
    std.os.exit(code);
}
// ---- hidden from the model
test { _ = &quit; }
