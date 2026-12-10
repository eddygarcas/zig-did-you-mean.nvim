---
when: std\.crypto\.random|std\.time\.(?:sleep|milliTimestamp|timestamp|nanoTimestamp|microTimestamp)|Thread\.sleep|has no member named '(?:sleep|milliTimestamp|timestamp|nanoTimestamp|microTimestamp)'
---
Sleeping and reading the clock go through `io: std.Io` (a parameter, or passed down from main):
- sleep: try io.sleep(std.Io.Duration.fromNanoseconds(ns), .awake); keep the old unit: nanoseconds -> fromNanoseconds, milliseconds -> fromMilliseconds.
- now: std.Io.Timestamp.now(io, .real) (wall clock) or .awake (for measuring); then .toMilliseconds(), .toSeconds() or .toNanoseconds().
Clocks: .real, .awake, .boot, .cpu_process, .cpu_thread.
- random bytes (was std.crypto.random): var bytes: [8]u8 = undefined; io.random(&bytes); then std.mem.readInt(u64, &bytes, .little) for a number.
