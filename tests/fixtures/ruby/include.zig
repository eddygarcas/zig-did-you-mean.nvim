pub fn hasVowel(word: []const u8) bool {
    for (word) |c| {
        if ("aeiou".include?(c)) return true;
    }
    return false;
}
// ---- hidden from the model
test { const t = @import("std").testing; try t.expect(hasVowel("cat")); try t.expect(!hasVowel("rhythm")); }
