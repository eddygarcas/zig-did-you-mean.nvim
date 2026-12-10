---
when: expected type '[^']+', found '\?|popOrNull|\.pop\(\)
---
A value of type ?T may be null. Unwrap it where it is used:
- `x.?` when it can't be null there (it panics in safe builds if it is),
- `x orelse default`, or `x orelse return error.Empty`, when it can,
- `if (x) |v| { ... }` to act only on a value.
ArrayList.pop() returns ?T (it replaced popOrNull).
