pub fn hasItems(count: usize) bool {
    if (count) return true;
    return false;
}
// ---- hidden from the model
test { try @import("std").testing.expect(hasItems(2) and !hasItems(0)); }
