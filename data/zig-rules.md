- `**` array repetition was REMOVED. Fill an array with one value: `const a: [10]u8 = @splat(0);` (needs a result type).
  Repeating a one-character string, `"x" ** n`, meant filling with that byte: `@splat('x')`.
- A variable cannot be used in its own initializer.
- "x" is a string, 'x' is a single byte (u8).
- Strings are compared with std.mem.eql(u8, a, b), joined at comptime with ++.
- No ++/-- statements: use += 1. No && or ||: use and / or. No ?: : use if (c) a else b.
- Casts take one argument and use the result type: const b: u8 = @intCast(a);
- Loops: for (items) |item| { }  and for (0..n) |i| { }
- Optionals: orelse, .?, if (opt) |v|. Errors: try, catch.
- std.ArrayList has no allocator inside: `var list: std.ArrayList(u8) = .empty;`, then pass it to calls:
  list.append(gpa, x), list.deinit(gpa). There is no ArrayList(T).init(allocator).
- For a deprecated name, use the replacement the standard library's note names, and keep the rest of the line.
- @memcpy(dest, source) needs both of the same length, or it panics: copying all of `src` into the start of `dst` is
  @memcpy(dst[0..src.len], src). `orelse` is for optionals (?T), `catch` for error unions (E!T).
- I/O goes through an `io: std.Io` value, passed in by the caller: sleeping is io.sleep(duration, clock), and
  file and directory methods (std.Io.Dir, std.Io.File) take io as their first argument after the receiver.
