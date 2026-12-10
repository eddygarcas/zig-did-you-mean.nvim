---
when: incompatible types: '[iu]\d+' and '[iu]\d+'|type '[iu]\d+' cannot represent|expected type '[iuf]\d+', found '[iuf]\d+'|@intCast|@truncate
---
Integers of different types don't mix by themselves:
- signed with unsigned: widen both to a type that holds every value, @as(i64, a) + b
- to a smaller type, when the value fits: @intCast(x); to keep only the low bits: @truncate(x)
- integer to float: @floatFromInt(x); float to integer: @intFromFloat(x)
Casts take their result type from where the value goes: const y: u8 = @intCast(x);
