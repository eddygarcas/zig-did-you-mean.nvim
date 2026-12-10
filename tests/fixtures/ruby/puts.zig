const std = @import("std");
pub fn greet() void {
    puts("Hello!");
}
// ---- hidden from the model
test { greet(); }
