-- The outdated-std check (OutdatedStdTest.kt), with the real zig: the std copy is built once into the
-- test home's cache (where the server keeps it too) and reused.
local h = require("tests.helpers")
local zigc = require("zig-did-you-mean.zig")
local outdated = require("zig-did-you-mean.outdated")

local function zig()
  return zigc.new(h.zig, nil, h.outdated_lib())
end

local function check(source, compiler)
  return h.await(function() return (compiler or zig()):check(source) end)
end

local function lines_of(result)
  local out = {}
  for _, e in ipairs(result.errors) do
    out[#out + 1] = e.line
  end
  table.sort(out)
  return out
end

local STAGE = zigc.Stage

return {
  outdated_calls_are_found_where_they_are = function()
    local source = table.concat({
      'const std = @import("std");',
      "pub fn f(gpa: std.mem.Allocator) ![]u8 {",
      "    var list: std.ArrayList(u8) = .empty;",
      "    defer list.deinit(gpa);",
      "    try list.append(gpa, 1);",
      "    _ = list.getLast();",
      "    _ = list.pop();",
      "    var buf: [10]u8 = undefined;",
      '    _ = try std.fmt.bufPrint(&buf, "{d}", .{1});',
      '    return std.fmt.allocPrint(gpa, "{d}", .{5});',
      "}",
    }, "\n") .. "\n"
    local result = check(source)
    h.eq(STAGE.OUTDATED, result.stage)
    -- ArrayList.pop is current, unlike DoublyLinkedList.pop: the compiler tells them apart.
    h.eq({ 6, 9, 10 }, lines_of(result))
    local messages = vim.tbl_map(function(e) return e.message end, result.errors)
    h.ok(vim.tbl_contains(messages, "Deprecated in favor of `mem.print`."), vim.inspect(messages))
  end,

  current_code_is_clean = function()
    local source = table.concat({
      'const std = @import("std");',
      "pub fn f(gpa: std.mem.Allocator) ![]u8 {",
      "    var list: std.ArrayList(u8) = .empty;",
      "    defer list.deinit(gpa);",
      "    try list.append(gpa, 1);",
      "    _ = list.pop();",
      '    return gpa.print("{d}", .{5});',
      "}",
    }, "\n") .. "\n"
    h.eq(STAGE.CLEAN, check(source).stage)
  end,

  type_errors_come_first_and_are_not_marked = function()
    local source = table.concat({
      'const std = @import("std");',
      "pub fn f(gpa: std.mem.Allocator, a: ?u32) !u32 {",
      '    const s = try std.fmt.allocPrint(gpa, "{d}", .{5});',
      "    gpa.free(s);",
      "    return a;",
      "}",
    }, "\n") .. "\n"
    local result = check(source)
    h.eq(STAGE.TYPES, result.stage)
    for _, e in ipairs(result.errors) do
      h.ok(not e.message:find(outdated.MARK, 1, true), e.message)
    end
  end,

  errors_inside_std_are_still_traced_to_the_caller = function()
    local result = check('const std = @import("std");\npub fn f(x: u32) u32 {\n    std.debug.print("{d}\\n", x);\n    return x;\n}\n')
    h.eq(STAGE.TYPES, result.stage)
    h.eq({ 3 }, lines_of(result))
  end,

  fixing_the_outdated_line_counts_as_fixed = function()
    local before = 'const std = @import("std");\npub fn f(b: []u8) ![]u8 {\n    return std.fmt.bufPrint(b, "{d}", .{1});\n}\n'
    local after = before:gsub("std%.fmt%.bufPrint%(", "std.mem.print(")
    h.ok(zigc.is_fixed(check(before), check(after), 3, '    return std.fmt.bufPrint(b, "{d}", .{1});'))
  end,

  -- std calls allocPrint inside binNameAlloc: using that must not unmark allocPrint for later checks.
  stds_own_use_of_something_outdated_does_not_hide_it_later = function()
    local home = vim.fn.tempname() .. "-std"
    local std = outdated.new(h.zig, home, function(problem) error(problem) end)
    local ok, err = pcall(function()
      local lib = h.await(function() return std:lib() end, 600000)
      local compiler = zigc.new(h.zig, nil, lib)
      local indirect = table.concat({
        'const std = @import("std");',
        "pub fn name(gpa: std.mem.Allocator) ![]u8 {",
        '    return std.zig.binNameAlloc(gpa, .{ .root_name = "a", .cpu_arch = .x86_64, .os_tag = .windows, .ofmt = .coff, .abi = .gnu, .output_mode = .Exe });',
        "}",
      }, "\n") .. "\n"
      h.eq(STAGE.CLEAN, check(indirect, compiler).stage)
      local direct = 'const std = @import("std");\npub fn f(gpa: std.mem.Allocator) ![]u8 {\n    return std.fmt.allocPrint(gpa, "{d}", .{5});\n}\n'
      h.eq({ 3 }, lines_of(check(direct, compiler)))
      local both = indirect .. direct:gsub("^[^\n]*\n", ""):gsub("fn f", "fn g")
      h.eq({ 6 }, lines_of(check(both, compiler)), "both at once")
    end)
    -- Without following links: the copy links to zig's own lib folders.
    require("zig-did-you-mean.util").rm_rf(home)
    if not ok then error(err, 0) end
  end,
}
