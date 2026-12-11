-- A test suggested for a goal: from the goal, the function's header and where it's called; compiled by
-- zig against the header (the body stubbed) before it is added, through the in-process server.
local h = require("tests.helpers")
local util = require("zig-did-you-mean.util")
local goals = require("zig-did-you-mean.goals")
local goaltest = require("zig-did-you-mean.goaltest")
local server = require("zig-did-you-mean.server")
local mock = require("tests.mock_ollama")

local SOURCE = table.concat({
  'const std = @import("std");',
  "",
  "fn countArgs(args: []const [:0]const u8) usize {",
  "    // goal: count the arguments after the program name",
  "}",
  "",
  "pub fn main(init: std.process.Init) !void {",
  "    const args = try init.minimal.args.toSlice(init.arena.allocator());",
  "    const n = countArgs(args);",
  '    std.debug.print("{d}\\n", .{n});',
  "}",
  "",
}, "\n")

local GOOD = 'test "countArgs" {\n    const args = &[_][:0]const u8{ "prog", "a", "b" };\n'
  .. "    try std.testing.expectEqual(@as(usize, 2), countArgs(args));\n"
  .. '    try std.testing.expectEqual(@as(usize, 0), countArgs(&[_][:0]const u8{"prog"}));\n}'
-- Passes a string where the header wants a slice of strings: zig says no.
local WRONG = 'test "countArgs" {\n    try std.testing.expectEqual(@as(usize, 2), countArgs("prog a b"));\n}'

local function setup()
  require("zig-did-you-mean").setup({ zig = h.zig, pick_ideas = false, plan_goals_ahead = false, progress_file = false,
    plans_dir = false, debounce = 50, ollama_url = "http://mock", suggest_fixes = false, fixes_file = false,
    check_outdated = false, review_edited = false, suggest_current_way = false, typing_hints = false })
  server.reset()
  require("zig-did-you-mean.zls").reset()
end

local function open(text)
  local dir = vim.fn.tempname() .. "-buf"
  vim.fn.mkdir(dir, "p")
  local path = dir .. "/main.zig"
  util.write_file(path, text)
  vim.cmd("silent! %bwipeout!")
  vim.cmd.edit(path)
  local buf = vim.api.nvim_get_current_buf()
  h.ok(vim.wait(10000, function() return #vim.lsp.get_clients({ bufnr = buf, name = server.NAME }) > 0 end), "attached")
  return buf
end

return {
  parameters_of_a_header = function()
    h.eq({ "args" }, goaltest.parameters("fn countArgs(args: []const [:0]const u8) usize {"))
    h.eq({ "T", "a", "b" }, goaltest.parameters("pub fn eql(comptime T: type, a: []const T, b: fn (x: u8) void) bool {"))
    h.eq({}, goaltest.parameters("fn f() void {"))
  end,

  the_body_is_stubbed_so_a_test_compiles = function()
    local lines = util.lines(SOURCE)
    local goal = goals.at(lines, 4)
    local start, stop = goaltest.function_range(lines, goal)
    h.eq({ 3, 5 }, { start, stop })
    local stub = goaltest.stubbed(lines, start, stop)
    h.eq("    _ = args;", stub[4])
    h.has(stub[5], "@panic(")
    h.eq("}", stub[6])
    h.eq("pub fn main(init: std.process.Init) !void {", stub[8])
  end,

  call_sites_come_with_the_lines_around_them = function()
    local lines = util.lines(SOURCE)
    local sites = goaltest.call_sites("countArgs", lines, 3, 5, {}, "x")
    h.eq(1, #sites)
    h.has(sites[1], "In this file, line 9:")
    h.has(sites[1], "const args = try init.minimal.args.toSlice(init.arena.allocator());")
  end,

  a_goal_in_main_says_why_it_gets_no_test = function()
    setup()
    local source = SOURCE:gsub("    const n = countArgs%(args%);", "    // goal: return the method whose name is the argument\n    const n = countArgs(args);")
    local buf = open(source)
    local shown
    local ui = require("zig-did-you-mean.ui")
    local show = ui.show
    ui.show = function(markdown) shown = markdown end
    local m = mock.install({})
    vim.api.nvim_win_set_cursor(0, { 9, 0 })
    vim.lsp.buf.code_action({ apply = true, filter = function(a)
      return a.title == "Goal: suggest a test from the goal and where it's called"
    end })
    h.ok(vim.wait(20000, function() return shown ~= nil end, 20), "answered")
    mock.uninstall()
    ui.show = show
    h.eq(0, #m.chats, "no model asked")
    h.has(shown, "a test can't call `main`")
    h.ok(not shown:find("nil", 1, true), shown)
  end,

  every_test_block_is_compiled = function()
    local zig = require("zig-did-you-mean.zig").new(h.zig, vim.fn.tempname() .. ".zig")
    local lines = util.lines(SOURCE)
    local goal = goals.at(lines, 4)
    -- The first block compiles; the second passes a string where a slice of strings goes.
    local two = GOOD .. "\n\n" .. WRONG:gsub('test "countArgs"', 'test "countArgs wrong"')
    local m = mock.install({ { code = two, examples = "" }, { code = GOOD, examples = "" } })
    local test = h.await(function()
      return goaltest.suggest(goal, lines, { zig = zig, version = zig:version(), ollama = require("zig-did-you-mean.ollama").new("http://mock", "m") }, {})
    end)
    mock.uninstall()
    h.eq(2, #m.chats, "the wrong second block was caught")
    h.eq(GOOD, test.code)
  end,

  a_suggested_test_is_compiled_by_zig_and_added = function()
    setup()
    -- The first answer doesn't compile against the header; the model is told so, and the second does.
    local m = mock.install({ { code = WRONG, examples = "" }, { code = GOOD, examples = "two after the name" } })
    local buf = open(SOURCE)
    local shown
    local ui = require("zig-did-you-mean.ui")
    local show = ui.show
    ui.show = function(markdown) shown = markdown end
    vim.api.nvim_win_set_cursor(0, { 4, 0 })
    local tick = vim.api.nvim_buf_get_changedtick(buf)
    vim.lsp.buf.code_action({ apply = true, filter = function(a)
      return a.title == "Goal: suggest a test from the goal and where it's called"
    end })
    h.ok(vim.wait(60000, function() return vim.api.nvim_buf_get_changedtick(buf) > tick and shown ~= nil end, 50), "added")
    mock.uninstall()
    ui.show = show
    h.eq(2, #m.chats)
    -- The model saw the goal, the header and where the function is called.
    local prompt = m.chats[1].messages[2].content
    h.has(prompt, "The goal: count the arguments after the program name")
    h.has(prompt, "fn countArgs(args: []const [:0]const u8) usize {")
    h.has(prompt, "const n = countArgs(args);")
    h.has(m.chats[2].messages[#m.chats[2].messages].content, "zig doesn't compile that test:")
    local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
    h.has(text, "}\n\n" .. GOOD .. "\n\npub fn main")
    h.has(shown, "I added a test below `countArgs`")
    h.has(shown, "- `try std.testing.expectEqual(@as(usize, 2), countArgs(args));`")
    -- With a test, goal help works as before.
    local lines = util.lines(text)
    h.eq(1, #goals.tests(lines, goals.at(lines, 4)))
  end,
}
