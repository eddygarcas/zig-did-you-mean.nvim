---
when: \[\]const u8|\[\]u8|\+= *\w+;|found '\[\]const u8'|allocPrintZ
---
Strings are byte slices ([]const u8). There is no + or += for strings:
- join at runtime with memory: try std.mem.concat(gpa, u8, &.{ a, b }) or try gpa.print("{s}{s}", .{ a, b }); free the result.
- `++` only joins values known at compile time (literals, comptime constants).
- a zero-terminated copy: try gpa.printSentinel("{s}", .{s}, 0) or try gpa.dupeSentinel(u8, s, 0).
Compare with std.mem.eql(u8, a, b), not ==.
