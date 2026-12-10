// expect: const neg = if (ok) false else true; => const neg = !ok;
pub fn f(ok: bool) bool {
    const neg = if (ok) false else true;
    return neg;
}
// ---- hidden
test {
    try @import("std").testing.expect(f(false) and !f(true));
}
