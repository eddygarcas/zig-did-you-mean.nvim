---
when: fixedBufferStream|getWritten|std\.fmt\.format\(|struct 'fmt' has no member named 'format'|\.writer\(\)|getStdOut|getStdErr
---
Writing formatted text goes through a *std.Io.Writer: try w.print("{d}\n", .{x}); std.fmt.format(w, ...) is gone.
A writer has a buffer: call try w.flush() when done.
stdout: var buf: [4096]u8 = undefined; var fw = std.Io.File.stdout().writer(io, &buf); const w = &fw.interface;
Into memory (was std.io.fixedBufferStream): var w: std.Io.Writer = .fixed(buf); try w.print(...); w.buffered() is what was written (was getWritten()).
