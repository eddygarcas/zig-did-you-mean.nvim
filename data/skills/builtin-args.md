---
when: @fieldParentPtr|@export|@setCold|@branchHint|expected \d+ arguments?, found \d+|expected pointer type, found 'fn
---
Builtins that changed:
- @fieldParentPtr("field", ptr): two arguments; the parent type comes from the result type (return type or `const p: *T = ...`).
- @export(&func, .{ .name = "name" }): takes a pointer to the function or variable.
- @setCold(true) is gone: write @branchHint(.cold) as the first statement of the function.
