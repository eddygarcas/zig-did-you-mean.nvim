pub fn nothing(ok: bool) !void {
    if (!ok) return error.Failed;
    return void{};
}
// ---- hidden from the model
const t = @import("std").testing;
test { try nothing(true); try t.expectError(error.Failed, nothing(false)); }
