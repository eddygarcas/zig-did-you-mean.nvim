const std = @import("std");
const Point = struct {
    x: i32,
    pub fn format(p: Point, comptime fmt: []const u8, options: std.fmt.FormatOptions, writer: anytype) !void {
        _ = fmt;
        _ = options;
        try writer.print("({d})", .{p.x});
    }
};
pub fn show(buf: []u8, p: Point) ![]u8 {
    return std.mem.print(buf, "at {f}", .{p});
}
// ---- hidden from the model
test { var b: [16]u8 = undefined; try std.testing.expectEqualStrings("at (3)", try show(&b, .{ .x = 3 })); }
