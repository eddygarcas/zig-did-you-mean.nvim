local h = require("tests.helpers")
local zigc = require("zig-did-you-mean.zig")
local S = zigc.Stage

local function compiler(file)
  return zigc.new(h.zig, file)
end

return {
  stages_and_errors = function()
    h.await(function()
      local z = compiler()
      local parse = z:check("fn f() void { x = ; }")
      h.eq(S.PARSE, parse.stage)
      h.eq(1, parse.errors[1].line)
      local ast = z:check("fn f() void {\n    const x = 1;\n}")
      h.eq(S.AST, ast.stage)
      h.eq({ line = 2, message = "unused local constant", hints = {} }, ast.errors[1])
      h.eq(S.AST, z:check('pub fn isAdmin(role: []const u8) bool {\n    return role == "admin";\n}\n').stage)
      local types = z:check("pub fn size(s: []const u8) usize {\n    return s.length;\n}\n")
      h.eq(S.TYPES, types.stage)
      h.eq(2, types.errors[1].line)
      h.has(types.errors[1].message, "no member named 'length'")
      h.eq(S.CLEAN, z:check("pub fn f() u8 {\n    return 1;\n}\n").stage)
    end)
  end,

  unsaved_text_is_checked_among_the_projects_files = function()
    local dir = vim.fn.tempname() .. "-project"
    vim.fn.mkdir(dir .. "/src", "p")
    local util = require("zig-did-you-mean.util")
    util.write_file(dir .. "/build.zig", "")
    util.write_file(dir .. "/src/other.zig", "pub fn two() u8 {\n    return 2;\n}\n")
    util.write_file(dir .. "/src/main.zig", "this is not what is checked")
    h.await(function()
      local z = compiler(dir .. "/src/main.zig")
      local ok = z:check('const other = @import("other.zig");\npub fn f() u8 {\n    return other.two();\n}\n')
      h.eq(S.CLEAN, ok.stage)
      local bad = z:check('const other = @import("other.zig");\npub fn f() u8 {\n    return other.three();\n}\n')
      h.eq(S.TYPES, bad.stage)
      h.eq(3, bad.errors[1].line)
    end)
    -- The project's own files are still there (links were removed, not what they point at).
    h.eq("pub fn two() u8 {\n    return 2;\n}\n", h.read(dir .. "/src/other.zig"))
    h.eq("this is not what is checked", h.read(dir .. "/src/main.zig"))
  end,

  errors_inside_std_are_traced_back_to_the_line = function()
    local found = zigc.errors(table.concat({
      "/z/lib/std/Io/Writer.zig:803:13: error: too few arguments",
      '            @compileError("too few arguments");',
      "referenced by:",
      "    print__func_963: /z/lib/std/debug.zig:330:39",
      "    f: <stdin>:3:5",
      "<stdin>:7:2: error: expected ';'",
      "/z/lib/std/mem.zig:44:5: note: declared here",
    }, "\n"))
    h.eq({ line = 3, message = "too few arguments", hints = {} }, found[1])
    h.eq({ line = 7, message = "expected ';'", hints = { "declared here [std/mem.zig:44]" } }, found[2])
  end,

  tests_run_and_their_failures_are_reported = function()
    h.await(function()
      local z = compiler()
      local source = 'const std = @import("std");\nfn f(x: u32) u32 { return x + 1; }\n'
        .. 'test "f adds" { try std.testing.expectEqual(2, f(1)); }\ntest "f wrong" { try std.testing.expectEqual(5, f(1)); }\n'
      h.eq(true, z:run_tests(source, { "f adds" }).passed)
      local failed = z:run_tests(source, { "f wrong" })
      h.eq(false, failed.passed)
      h.has(failed.failures, "expected 5, found 2")
      h.has(failed.failures, 'at: test "f wrong" { try std.testing.expectEqual(5, f(1)); }')
      h.ok(not failed.failures:find("the following test command", 1, true))
      h.eq(false, z:run_tests(source, { "nothing" }).passed, "no test ran")
      -- Every check with what the code gave, not only the first that failed.
      local lines = z:run_tests('const std = @import("std");\npub fn countLines(text: []const u8) usize {\n'
        .. "    var n: usize = 0;\n    for (text) |c| { if (c == '\\n') n += 1; }\n    return n + 1;\n}\n"
        .. 'test "countLines" {\n    try std.testing.expectEqual(3, countLines("a\\nb\\nc"));\n'
        .. '    try std.testing.expectEqual(2, countLines("a\\nb\\n"));\n    try std.testing.expectEqual(0, countLines(""));\n}\n',
        { "countLines" }).failures
      h.has(lines, 'passes: try std.testing.expectEqual(3, countLines("a\\nb\\nc"));')
      h.has(lines, 'FAILS:  try std.testing.expectEqual(0, countLines(""));  -> your code gave 1')
      -- The same through an alias of std.testing.
      local aliased = z:run_tests('const std = @import("std");\nconst t = std.testing;\nfn half(n: u32) u32 {\n    return n / 2 + 1;\n}\n'
        .. 'test "half" {\n    try t.expectEqual(2, half(4));\n    try t.expect(half(0) == 0);\n}\n', { "half" }).failures
      h.has(aliased, "FAILS:  try t.expectEqual(2, half(4));  -> your code gave 3")
      h.has(aliased, "FAILS:  try t.expect(half(0) == 0);")
      -- A string that differs: both strings, so the model sees what its code made.
      local strings = z:run_tests('const std = @import("std");\nfn j() []const u8 { return "a,b, c"; }\n'
        .. 'test "j" { try std.testing.expectEqualStrings("a, b, c", j()); }\n', { "j" })
      h.has(strings.failures, "expected this output")
      h.has(strings.failures, "\na, b, c\n")
      h.has(strings.failures, "instead found this")
      h.has(strings.failures, "\na,b, c")
    end)
  end,

  version_and_langref = function()
    h.await(function()
      local z = compiler()
      h.ok(z:version():match("^%d+%.%d+"), z:version())
      h.eq("https://ziglang.org/documentation/" .. z:version() .. "/", z:langref())
      h.ok(z:std_dir(), "std found")
    end)
  end,
}
