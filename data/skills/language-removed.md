---
when: usingnamespace|WithOverflow|vector index not comptime known
---
usingnamespace is gone. To re-export, name each declaration: pub const max_len = limits.max_len;
Overflow builtins return a tuple: const r = @mulWithOverflow(a, b); r[0] is the result, r[1] is 1 on overflow.
They take no type and no result pointer (was @mulWithOverflow(u32, a, b, &result) returning bool).
A vector can't be indexed by a runtime value: copy it to an array first, const arr: [4]u32 = v; arr[i].
