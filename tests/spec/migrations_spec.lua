-- MigrationsTest.kt, ported: mechanical rewrites of old Zig, tried before the model.
local h = require("tests.helpers")
local migrations = require("zig-did-you-mean.migrations")
local suggester = require("zig-did-you-mean.suggester")
local functions = require("zig-did-you-mean.functions")
local zigc = require("zig-did-you-mean.zig")

local line = migrations.line

local function has(input, expected)
  local out = line(input)
  h.ok(vim.tbl_contains(out, expected), input .. " -> " .. vim.inspect(out))
end

return {
  builtins_and_casts = function()
    h.eq("    return @intFromEnum(e); // code", line("    return @enumToInt(e); // code")[1])
    h.eq({ "return @intCast(x);", "return @as(u8, @intCast(x));" }, vim.list_slice(line("return @intCast(u8, x);"), 1, 2))
    h.eq("return @ptrCast(@alignCast(p));", line("return @ptrCast(*u32, @alignCast(4, p));")[1])
    h.eq("return @intFromFloat(x);", line("return @floatToInt(i32, x);")[1])
  end,

  removed_std_functions = function()
    h.eq({ "@memcpy(dst[0..src.len], src);" }, line("std.mem.copy(u8, dst, src);"))
    h.eq({ "@memset(dst, 0);" }, line("std.mem.set(u8, dst, 0);"))
    h.eq({ 'var it = std.mem.splitSequence(u8, s, ",");' }, line('var it = std.mem.split(u8, s, ",");'))
    h.eq({ "std.mem.sort(u32, a, {}, std.sort.asc(u32));" }, line("std.sort.sort(u32, a, {}, std.sort.asc(u32));"))
    h.eq({ "for (items, 0..) |item, i| s += item * i;" }, line("for (items) |item, i| s += item * i;"))
    has("var list = std.ArrayListUnmanaged(u8){};", "var list: std.ArrayList(u8) = .empty;")
    h.eq({}, line("const x = 5;"))
    h.eq({ "return std.mem.readInt(u32, buf, .big);" }, line("return std.mem.readIntBig(u32, buf);"))
    h.eq({ "    mem.writeInt(u16, &b, v, .little);" }, line("    mem.writeIntLittle(u16, &b, v);"))
    h.eq({ 'return @fieldParentPtr("b", p);', 'return @as(*Pair, @fieldParentPtr("b", p));' },
      line('return @fieldParentPtr(Pair, "b", p);'))
    h.eq({ '    std.debug.print("x", .{});' }, line('    std.debug.warn("x", .{});'))
    h.eq({ "return @min(a, b);" }, line("return std.math.min(a, b);"))
    has("    var gpa = std.heap.GeneralPurposeAllocator(.{}){};", "    var gpa: std.heap.DebugAllocator(.{}) = .init;")
    has("    var gpa = std.heap.GeneralPurposeAllocator(.{}){};", "    var gpa = std.heap.SafeAllocator.init(std.heap.page_allocator, .{});")
    h.eq({ "pub fn first(name: []const u8) u8 {" }, line("pub fn first(name: string) u8 {"))
    h.eq({ "    var y: i32 = x;" }, line("    var y: int = x;"))
    h.eq({ "    p.* = 5;" }, line("    *p = 5;"))
    h.eq({}, line("const n = string.len;"), "a value named like a type stays")
  end,

  containers_take_the_allocator_in_each_call = function()
    local lines = {
      "pub fn render(gpa: std.mem.Allocator, n: u32) ![]u8 {",
      "    var out = std.ArrayList(u8).init(gpa);",
      "    errdefer out.deinit();",
      '    try out.writer().print("n={d}", .{n});',
      '    try out.appendSlice("!");',
      "    return out.toOwnedSlice();",
      "}",
    }
    local zig = zigc.new(h.zig)
    local members = h.await(function()
      return require("zig-did-you-mean.stdapi").new(zig:std_dir()):members("array_list.Aligned")
    end)
    local rewritten = migrations.unmanaged(lines, functions.find(lines)[1], 2, members)
    h.eq(table.concat({
      "pub fn render(gpa: std.mem.Allocator, n: u32) ![]u8 {",
      "    var out: std.ArrayList(u8) = .empty;",
      "    errdefer out.deinit(gpa);",
      '    try out.print(gpa, "n={d}", .{n});',
      '    try out.appendSlice(gpa, "!");',
      "    return out.toOwnedSlice(gpa);",
      "}",
    }, "\n"), rewritten)
  end,

  renamed_tags = function()
    h.eq({ "std.mem.writeInt(u32, b, v, .little);" },
      migrations.for_error("std.mem.writeInt(u32, b, v, .Little);", "enum 'lang.Endian' has no member named 'Little'"))
    h.eq('return @typeInfo(T).@"struct".fields;',
      migrations.for_error("return @typeInfo(T).Struct.fields;", "no field named 'Struct' in union 'lang.Type'")[1])
    h.ok(vim.tbl_contains(migrations.for_error("x == .ComptimeInt", "no field named 'ComptimeInt' in enum 'x'"), "x == .comptime_int"))
    h.eq({}, migrations.for_error("x.Foo", "use of undeclared identifier 'Foo'"))
  end,

  strings_keep_their_text = function()
    local keeps = suggester.keeps_text
    h.ok(keeps('bufPrint(buf, "hi {}", .{name})', 'bufPrint(buf, "hi {s}", .{name})'))
    h.ok(keeps('std.debug.println("hello");', 'std.debug.print("hello\\n", .{});'))
    h.ok(keeps("@import(std)", '@import("std")'))
    h.ok(keeps('var a = "0" ** 100;', "var a: [100]u8 = @splat('0');"))
    h.ok(not keeps('bufPrint(buf, "hi {}", .{name})', 'bufPrint(buf, "hi {s}??", .{name})'))
    h.ok(not keeps('eql(u8, s, "yes")', 'eql(u8, s, "no")'))
  end,

  habits_from_other_languages = function()
    has("    const n = std.fmt.parseInt(u32, s, 10)?;", "    const n = try std.fmt.parseInt(u32, s, 10);")
    has("    const y = x as u32;", "    const y = @as(u32, x);")
    has("    return x ** 2;", "    return x * x;")
    has('    return c in "aeiou";', '    return std.mem.indexOfScalar(u8, "aeiou", c) != null;')
    has("    var counts: u32[4] = .{ 0, 0, 0, 0 };", "    var counts: [4]u32 = .{ 0, 0, 0, 0 };")
    has('    std.debug.printf("value %d of %s\\n", x, name);', '    std.debug.print("value {d} of {s}\\n", .{x, name});')
    has("    return @call(.{}, twice, .{4});", "    return @call(.auto, twice, .{4});")
    has("    return std.mem.alignForward(n, 8);", "    return std.mem.alignForward(usize, n, 8);")
    has("    return std.cstr.cmp(a, b) == 0;", "    return std.mem.orderZ(u8, a, b) == .eq;")
    has('    return std.fmt.bufPrint(buf, "{s}", .{std.fmt.fmtSliceHexLower(bytes)});', '    return std.fmt.bufPrint(buf, "{x}", .{bytes});')
    for _, out in ipairs(line("const z = [_]u8{0} ** 4;")) do
      h.ok(not (out:find("*", 1, true) and not out:find("**", 1, true)), "an array repeated stays: " .. out)
    end
  end,

  printf_specifiers_may_become_placeholders = function()
    h.ok(suggester.keeps_text('printf("value %d\\n", x);', 'print("value {d}\\n", .{x});'))
    h.ok(not suggester.keeps_text('printf("value %d\\n", x);', 'print("val {d}\\n", .{x});'))
  end,

  release_note_renames = function()
    has('    return std.mem.print(buf, "{}", .{std.fmt.fmtIntSizeDec(n)});', '    return std.mem.print(buf, "{B}", .{n});')
    has('    return std.mem.print(buf, "\\"{}\\"", .{std.zig.fmtEscapes(s)});', '    return std.mem.print(buf, "\\"{f}\\"", .{std.zig.fmtString(s)});')
    has("    return @qualCast([]u8, s);", "    return @constCast(s);")
    has('const keywords = std.ComptimeStringMap(u8, .{ .{ "if", 1 } });', 'const keywords = std.StaticStringMap(u8).initComptime(.{ .{ "if", 1 } });')
    has("    return @Type(.{ .int = .{ .signedness = .unsigned, .bits = 10 } });", "    return @Int(.unsigned, 10);")
    has("    var set = std.bit_set.IntegerBitSet(8).initEmpty();", "    var set: std.bit_set.Integer(8) = .empty;")
    has("    return @splat(4, @as(u8, 4));", "    return @splat(@as(u8, 4));")
    has('    return std.fmt.bufPrintZ(buf, "item{d}", .{n});', '    return std.mem.printSentinel(buf, "item{d}", .{n}, 0);')
  end,

  format_method_loses_its_format_string_and_options = function()
    local old = "    pub fn format(p: Point, comptime fmt: []const u8, options: std.fmt.FormatOptions, writer: anytype) !void {\n"
      .. "        _ = fmt;\n        _ = options;\n        try writer.print(\"({d})\", .{p.x});\n    }"
    h.eq("    pub fn format(p: Point, writer: *std.Io.Writer) std.Io.Writer.Error!void {\n        try writer.print(\"({d})\", .{p.x});\n    }",
      migrations.format_method({ start = 1, stop = 5, text = old }))
  end,

  c_cast_narrows_like_c = function()
    local out = line("    return (u8)x;")
    local t, i
    for n, o in ipairs(out) do
      if o == "    return @truncate(x);" then t = n end
      if o == "    return @intCast(x);" then i = n end
    end
    h.ok(t and i and t < i, vim.inspect(out))
  end,
}
