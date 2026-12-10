---
when: expected ']', found ':'|undeclared identifier '(?:True|False|None|nil|len|elif|println|printf)'|cannot represent integer value '-|found ':='|expected '=', found 'an identifier'|expected ',' after (?:field|initializer)
---
Zig, not Python, Go or C:
- slices: s[1..], s[a..b]; the last item is s[s.len - 1] (no negative indexes)
- true, false, null; length is s.len (a field, not a function)
- `} else if (c) {` (no elif); conditions in parentheses: if (x), while (x)
- declare with `const x = 5;` or `var x: u32 = 5;` (no :=, the type comes after a colon)
- struct fields end with commas: `x: i32,`
- print with std.debug.print("{d}\n", .{x}); there is no println
