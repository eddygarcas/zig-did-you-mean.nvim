-- Finishing the line being typed: what an unfinished builtin call needs, from the types the file
-- declares and the hints model, offered only once zig accepts it; at the cursor, in completion and as a
-- code action, through the in-process server.
local h = require("tests.helpers")
local util = require("zig-did-you-mean.util")
local finish = require("zig-did-you-mean.finish")
local hints = require("zig-did-you-mean.hints")
local server = require("zig-did-you-mean.server")
local mock = require("tests.mock_ollama")

local cursor

local function zls_path()
  local p = vim.fn.exepath("zls")
  if p == "" then io.stdout:write("    (no zls on PATH: skipped)\n") return nil end
  return p
end

local function setup(opts)
  require("zig-did-you-mean").setup(vim.tbl_extend("force", { zig = h.zig, pick_ideas = false, plan_goals_ahead = false,
    progress_file = false, plans_dir = false, debounce = 50, ollama_url = "http://mock", suggest_fixes = false,
    fixes_file = false, typing_delay = 50, check_outdated = false, review_edited = false,
    suggest_current_way = false }, opts or {}))
  server.reset()
  require("zig-did-you-mean.zls").reset()
  hints.typing_mode = function() return true end
  hints.position = function() return cursor end
end

local function open(text)
  local dir = vim.fn.tempname() .. "-buf"
  vim.fn.mkdir(dir, "p")
  local path = dir .. "/main.zig"
  util.write_file(path, text)
  vim.cmd("silent! %bwipeout!")
  vim.cmd.edit(path)
  local buf = vim.api.nvim_get_current_buf()
  h.ok(vim.wait(10000, function() return #vim.lsp.get_clients({ bufnr = buf, name = server.NAME }) > 0 end), "server attached")
  return buf
end

--- Line [line] becomes [text], with the cursor at [col] (default: its end), as typed.
local function type_line(buf, line, text, col)
  vim.api.nvim_buf_set_lines(buf, line - 1, line, false, { text })
  cursor = { line, col or #text }
end

local function paused(buf)
  local uri = vim.uri_from_bufnr(buf)
  h.ok(vim.wait(30000, function()
    return server.checked_version(uri) == vim.lsp.util.buf_versions[buf] and not hints.pending(uri) and not server.busy(uri)
  end, 20), "paused")
  vim.wait(30)
end

local function hint_diagnostics(buf)
  return vim.diagnostic.get(buf, { namespace = hints.NS })
end

local function complete(buf, line, col)
  local c = vim.lsp.get_clients({ bufnr = buf, name = server.NAME })[1]
  local resp = c:request_sync("textDocument/completion", {
    textDocument = { uri = vim.uri_from_bufnr(buf) }, position = { line = line - 1, character = col },
  }, 10000, buf)
  return resp.result
end

local function apply(buf, line, title)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  vim.api.nvim_win_set_cursor(0, { line, 0 })
  vim.lsp.buf.code_action({ apply = true, filter = function(a) return a.title == title end })
  h.ok(vim.wait(5000, function() return vim.api.nvim_buf_get_changedtick(buf) > tick end, 10), "applied " .. title)
end

local ARRAY = table.concat({
  'const std = @import("std");',
  "",
  "pub fn main() void {",
  "    var intern: [100]u8 = undefined;",
  "    intern[0] = 1;",
  '    std.debug.print("{d}\\n", .{intern[0]});',
  "}",
  "",
}, "\n")

return {
  unfinished_lines = function()
    h.ok(finish.unfinished("    intern = @splat(", ""))
    h.ok(finish.unfinished("    intern = @splat(", ")"), "an editor that closes the parenthesis")
    h.ok(finish.unfinished("    const n: u8 = ", ""))
    h.ok(not finish.unfinished("    intern = @splat(0);", ""))
    h.ok(not finish.unfinished("    foo(", "bar);"), "more than closing after the cursor")
    h.ok(not finish.unfinished("    // intern = @splat(", ""))
  end,

  types_declared_above = function()
    local lines = { "fn f(len: usize, out: []u8) void {", "    var buf: [8]f32 = undefined;", "    const v: @Vector(4, i32) = undefined;", "" }
    h.eq("usize", finish.declared_type(lines, 4, "len"))
    h.eq("[]u8", finish.declared_type(lines, 4, "out"))
    h.eq("[8]f32", finish.declared_type(lines, 4, "buf"))
    h.eq("f32", finish.element_type("[8]f32"))
    h.eq("i32", finish.element_type("@Vector(4, i32)"))
    h.eq("u8", finish.element_type("[_:0]u8"))
    h.eq({ "null" }, finish.plain_values("?u8"))
    h.eq({ "false" }, finish.plain_values("bool"))
  end,

  splat_fills_the_array_declared_above = function()
    setup()
    local buf = open(ARRAY)
    type_line(buf, 5, "    intern = @splat(")
    paused(buf)
    local d = hint_diagnostics(buf)
    h.eq(1, #d)
    h.has(d[1].message, "Finish it: intern = @splat(0);")
    h.has(d[1].message, "@splat(element: anytype) anytype: Produces an array or vector where each element is the value")
    -- First in completion, replacing the rest of the line.
    local result = complete(buf, 5, #"    intern = @splat(")
    h.eq("intern = @splat(0);", result.items[1].label)
    h.eq("checked by zig", result.items[1].labelDetails.description)
    h.eq("0);", result.items[1].textEdit.newText)
    apply(buf, 5, "Finish: intern = @splat(0);")
    h.eq("    intern = @splat(0);", vim.api.nvim_buf_get_lines(buf, 4, 5, false)[1])
  end,

  the_parenthesis_an_editor_closed_is_kept_once = function()
    setup()
    local buf = open(ARRAY)
    type_line(buf, 5, "    intern = @splat()", #"    intern = @splat(")
    paused(buf)
    h.has(hint_diagnostics(buf)[1].message, "Finish it: intern = @splat(0);")
    apply(buf, 5, "Finish: intern = @splat(0);")
    h.eq("    intern = @splat(0);", vim.api.nvim_buf_get_lines(buf, 4, 5, false)[1])
  end,

  memset_on_its_own_fills_an_array_above = function()
    setup()
    local buf = open(ARRAY)
    type_line(buf, 5, "    @memset(")
    paused(buf)
    h.has(hint_diagnostics(buf)[1].message, "Finish it: @memset(&intern, 0);")
  end,

  memset_passes_over_a_slice_of_strings = function()
    setup()
    -- `name` ([]const u8) and `names` (strings, which have no plain value) don't stop the array above.
    local buf = open(ARRAY:gsub("pub fn main%(%) void {", "fn fill(name: []const u8, names: [][]const u8) void {\n    _ = name;\n    _ = names;"))
    type_line(buf, 7, "    @memset(")
    paused(buf)
    h.has(hint_diagnostics(buf)[1].message, "Finish it: @memset(&intern, 0);")
  end,

  the_models_ways_are_offered_only_if_zig_accepts_them = function()
    setup({ member_hints = true, hints = { url = "http://mock-hints" } })
    local source = table.concat({
      "pub fn small(len: usize, name: []const u8) u8 {",
      "    _ = name;",
      "    const n: u8 = 0;",
      "    return n;",
      "}",
      "",
    }, "\n")
    -- The first answer names something that doesn't exist; the second is right.
    local m = mock.install({}, { fill = { "lenght)", "len)" } })
    local buf = open(source)
    type_line(buf, 3, "    const n: u8 = @intCast(")
    paused(buf)
    mock.uninstall()
    h.ok(#m.fills >= 1, "the hints model was asked")
    local d = hint_diagnostics(buf)
    h.eq(1, #d)
    h.has(d[1].message, "Finish it: const n: u8 = @intCast(len);")
    h.ok(not d[1].message:find("lenght", 1, true), "zig rejected the misspelled name")
    h.ok(not d[1].message:find("@intCast(name)", 1, true), "nor a slice where an integer goes")
  end,

  a_line_zig_skips_says_so = function()
    setup()
    local source = ARRAY:gsub("pub fn main", "fn unused")
    local buf = open(source)
    type_line(buf, 5, "    intern = @splat(")
    paused(buf)
    local d = hint_diagnostics(buf)
    h.eq(1, #d)
    h.has(d[1].message, "Finish it: intern = @splat(0);")
    h.has(d[1].message, "Nothing calls this function yet")
  end,

  how_values_fit_a_parameter = function()
    h.eq("a", finish.fit("a", "[]const u8", "[]const u8"))
    h.eq("&buf", finish.fit("buf", "[100]u8", "[]const u8"))
    h.eq("&buf", finish.fit("buf", "[100]u8", "[]u8"))
    h.eq(nil, finish.fit("s", "[]const u8", "[]u8"), "a const slice can't become a mutable one")
    h.eq("s", finish.fit("s", "[]u8", "[]const u8"))
    h.eq("&n", finish.fit("n", "u32", "*u32"))
    h.eq("n", finish.fit("n", "u32", "?u32"))
    h.eq(nil, finish.fit("n", "u32", "u8"))
  end,

  a_signature_is_filled_from_the_names_in_scope = function()
    local sig = { label = "fn eql(comptime T: type, a: []const T, b: []const T) bool", active = 1, params = {
      { name = "T", type = "type", comptime = true }, { name = "a", type = "[]const T" }, { name = "b", type = "[]const T" } } }
    local names = { { name = "word", type = "[]const u8" }, { name = "buf", type = "[16]u8" }, { name = "n", type = "usize" } }
    local ways = util.map(finish.from_signature(sig, names, nil, ""), function(w) return w.text end)
    -- Two different names before the same one twice.
    h.eq("u8, word, &buf", ways[1])
    -- Partway through the second argument.
    sig.active = 2
    sig.params[2].type = "[]const u8"
    sig.params[3].type = "[]const u8"
    local typed = util.map(finish.from_signature(sig, names, nil, "bu"), function(w) return w.text end)
    h.eq("&buf, word", typed[1])
  end,

  with_zls_a_std_call_gets_its_arguments = function()
    if not zls_path() then return end
    setup()
    local source = table.concat({
      "pub fn same(word: []const u8) bool {",
      '    const other: [5]u8 = "hello".*;',
      "    const result = false;",
      "    return result;",
      "}",
      "",
    }, "\n")
    local buf = open('const std = @import("std");\n' .. source)
    type_line(buf, 4, "    const result = std.mem.eql(")
    paused(buf)
    local d = hint_diagnostics(buf)
    h.eq(1, #d)
    h.has(d[1].message, "Finish it: const result = std.mem.eql(u8, word, ")
    h.has(d[1].message, "fn eql(comptime T: type, a: []const T, b: []const T) bool")
    h.has(d[1].message, "From: `word` is `[]const u8` (line 2)")
  end,

  with_zls_your_own_function_gets_its_arguments = function()
    if not zls_path() then return end
    setup()
    local source = table.concat({
      "/// The area of a rectangle.",
      "fn area(w: u32, h: u32) u32 {",
      "    return w * h;",
      "}",
      "",
      "pub fn room(name: []const u8, width: u32, height: u32) u32 {",
      "    _ = name;",
      "    const a: u32 = 0;",
      "    return a;",
      "}",
      "",
    }, "\n")
    local buf = open(source)
    type_line(buf, 8, "    const a: u32 = area(")
    paused(buf)
    local d = hint_diagnostics(buf)
    h.eq(1, #d)
    -- Names like the parameters' (w, h) first.
    h.has(d[1].message, "Finish it: const a: u32 = area(width, height);")
    h.has(d[1].message, "fn area(w: u32, h: u32) u32: The area of a rectangle.")
    h.has(d[1].message, "From: `a` is `u32`")
    h.has(d[1].message, "`width` is `u32` (line 6)")
    -- Partway through the second argument, only what starts that way.
    type_line(buf, 8, "    const a: u32 = area(width, he")
    paused(buf)
    h.has(hint_diagnostics(buf)[1].message, "Finish it: const a: u32 = area(width, height);")
  end,

  with_zls_an_assignment_takes_a_name_of_its_type = function()
    if not zls_path() then return end
    setup()
    local source = table.concat({
      "pub fn pick(first: u8, list: []const u8) u8 {",
      "    _ = list;",
      "    var chosen: u8 = 1;",
      "    chosen = 2;",
      "    return chosen;",
      "}",
      "",
    }, "\n")
    local buf = open(source)
    type_line(buf, 4, "    chosen = ")
    paused(buf)
    h.has(hint_diagnostics(buf)[1].message, "Finish it: chosen = first;")
  end,

  with_zls_a_method_gets_what_is_inside_the_values_in_scope = function()
    if not zls_path() then return end
    setup()
    local source = table.concat({
      'const std = @import("std");',
      "",
      "pub fn main(init: std.process.Init) !void {",
      "    _ = init;",
      "}",
      "",
    }, "\n")
    local buf = open(source)
    -- The receiver (`args`) isn't an argument; an allocator is found inside `init`; the value isn't
    -- used yet, which zig says of the statement, not of the call.
    type_line(buf, 4, "    try init.minimal.args.toSlice(")
    paused(buf)
    local d = hint_diagnostics(buf)
    h.eq(1, #d)
    h.has(d[1].message, "Finish it: try init.minimal.args.toSlice(init.arena.allocator());")
    h.has(d[1].message, "fn toSlice(a: Args, arena: Allocator)")
    h.has(d[1].message, "From: `init.arena.allocator()` is `Allocator` (line 3)")
    h.has(d[1].message, "Its value isn't used yet")
    h.has(d[1].message, "init.gpa")
    -- With a name for it, it's simply finished.
    type_line(buf, 4, "    const args = try init.minimal.args.toSlice(")
    paused(buf)
    local m = hint_diagnostics(buf)[1].message
    h.has(m, "Finish it: const args = try init.minimal.args.toSlice(init.arena.allocator());")
    h.ok(not m:find("isn't used yet", 1, true), m)
  end,

  without_zls_the_files_own_declarations_still_work = function()
    setup({ zls = false })
    local buf = open(ARRAY)
    type_line(buf, 5, "    intern = @splat(")
    paused(buf)
    h.has(hint_diagnostics(buf)[1].message, "Finish it: intern = @splat(0);")
  end,

  nothing_when_the_line_is_finished = function()
    setup()
    local buf = open(ARRAY)
    type_line(buf, 5, "    intern = @splat(7);")
    paused(buf)
    h.eq({}, hint_diagnostics(buf))
  end,
}
