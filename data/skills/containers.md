---
when: BoundedArray|std\.fifo|LinearFifo|ArrayHashMap|PriorityQueue|has no member named '(?:add|remove|removeOrNull)'
---
std.BoundedArray is gone. A list with fixed storage is an ArrayList over a buffer:
  var storage: [4]u8 = undefined;
  var list: std.ArrayList(u8) = .initBuffer(&storage);
  list.appendAssumeCapacity(x);   // or: try list.appendBounded(x); fails with error.OutOfMemory when full
The items are list.items (BoundedArray's .slice()), the count list.items.len.
Containers don't keep an allocator: start them as .empty and pass it to each call that allocates.
  var seen: std.array_hash_map.Auto(K, V) = .empty;   // was std.AutoArrayHashMap(K, V).init(gpa)
  try seen.put(gpa, k, v); defer seen.deinit(gpa);   // StringArrayHashMap: std.array_hash_map.String(V)
  var q: std.PriorityQueue(T, Ctx, lessThan) = .empty; try q.push(gpa, x); q.pop() (was add, removeOrNull)
