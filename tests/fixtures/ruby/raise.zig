pub fn checkAge(age: i32) !i32 {
    if (age < 0) raise "age can't be negative";
    return age;
}
// ---- hidden from the model
test { const t = @import("std").testing; try t.expectEqual(3, try checkAge(3)); try t.expect(if (checkAge(-1)) |_| false else |_| true); }
