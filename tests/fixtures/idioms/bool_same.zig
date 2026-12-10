// expect: return if (a > b) true else false; => return a > b;
pub fn f(a: u32, b: u32) bool {
    return if (a > b) true else false;
}
// ---- hidden
test {
    try @import("std").testing.expect(f(2, 1) and !f(1, 2));
}
