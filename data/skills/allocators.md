---
when: stackFallback|StackFallbackAllocator|BufferFirstAllocator
---
std.heap.stackFallback(n, gpa) is gone: a buffer first, then the fallback allocator:
  var buf: [64]u8 = undefined;
  var sf: std.heap.BufferFirstAllocator = .init(&buf, gpa);
  const a = sf.allocator();   // was sf.get()
Keep freeing what you allocate as before: an ArenaAllocator in its place would never free it.
