const std = @import("std");
pub fn size(io: std.Io, dir: std.Io.Dir, gpa: std.mem.Allocator) !usize {
    const data = try dir.readFileAlloc(gpa, "x.txt", 1024);
    defer gpa.free(data);
    return data.len;
}
// ---- hidden from the model
test {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "x.txt", .data = "abc" });
    try std.testing.expectEqual(3, try size(std.testing.io, tmp.dir, std.testing.allocator));
}
