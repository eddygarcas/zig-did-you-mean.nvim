pub fn name(n: u8) []const u8 {
    case n
    when 1 then return "one";
    when 2 then return "two";
    else return "many";
    end
}
// ---- hidden from the model
test { const t = @import("std").testing; try t.expectEqualStrings("two", name(2)); try t.expectEqualStrings("many", name(9)); }
