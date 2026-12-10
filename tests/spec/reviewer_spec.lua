-- The review of edited functions (ReviewerTest.kt, and the IDE test of a review through the server).
local h = require("tests.helpers")
local util = require("zig-did-you-mean.util")
local functions = require("zig-did-you-mean.functions")
local fixes = require("zig-did-you-mean.fixes")
local reviewer = require("zig-did-you-mean.reviewer")
local server = require("zig-did-you-mean.server")
local working = require("zig-did-you-mean.working")
local mock = require("tests.mock_ollama")

local SOURCE = table.concat({
  'const std = @import("std");',
  "extern fn puts(s: [*:0]const u8) c_int;",
  "const S = struct {",
  "    pub fn get(self: S) u8 {",
  "        _ = self;",
  "        return '}'; // a brace in a char literal: }",
  "    }",
  "};",
  "pub fn text() []const u8 {",
  '    const s = "{ not a block";',
  "    return s;",
  "}",
  'test "f" {',
  "    const t =",
  "        \\\\{ in a multiline string",
  "    ;",
  "    _ = t;",
  "}",
}, "\n")

local function plausible(a, b)
  return reviewer.plausible(a, b)
end

-- Through the server ---------------------------------------------------------------------------

local function setup()
  require("zig-did-you-mean").setup({ zig = h.zig, pick_ideas = false, plan_goals_ahead = false,
    progress_file = false, plans_dir = false, debounce = 50, ollama_url = "http://mock", suggest_fixes = false,
    fixes_file = false, check_outdated = false, suggest_current_way = true, review_edited = true,
    review = { url = "http://mock-review", model = "reviewer" } })
  server.reset()
  fixes.set_shared(fixes.store(nil))
  working.REVIEW_PAUSE = 50
end

local function open(text, name)
  local dir = vim.fn.tempname() .. "-buf"
  vim.fn.mkdir(dir, "p")
  local path = dir .. "/" .. (name or "main.zig")
  util.write_file(path, text)
  vim.cmd("silent! %bwipeout!")
  vim.cmd.edit(path)
  local buf = vim.api.nvim_get_current_buf()
  h.ok(vim.wait(10000, function() return #vim.lsp.get_clients({ bufnr = buf, name = server.NAME }) > 0 end), "server attached")
  return buf
end

local function settled(buf)
  local uri = vim.uri_from_bufnr(buf)
  h.ok(vim.wait(60000, function()
    return server.checked_version(uri) == vim.lsp.util.buf_versions[buf] and not server.busy(uri)
  end, 20), "checked")
  vim.wait(50)
end

local function messages(buf)
  return util.map(vim.diagnostic.get(buf), function(d) return d.message end)
end

return {
  functions_are_found_with_their_bodies = function()
    local found = functions.find(util.lines(SOURCE))
    h.eq({ { 4, 7 }, { 9, 12 }, { 13, 18 } }, util.map(found, function(f) return { f.start, f.stop } end))
    local typed = functions.find({ "pub fn f() error{Oops}!void {", "    return error.Oops;", "}" })
    h.eq({ { 1, 3 } }, util.map(typed, function(f) return { f.start, f.stop } end), "a return type with braces")
    h.ok(util.starts_with(found[1].text, "    pub fn get") and util.ends_with(found[1].text, "\n    }"))
  end,

  rewrites_must_keep_the_lines_names_and_values = function()
    h.ok(plausible("    return if (a > b) a else b;", "    return @max(a, b);"))
    h.ok(plausible("var list = std.ArrayList(u8).init(gpa);", "var list: std.ArrayList(u8) = .empty;"))
    h.ok(plausible("while (i < n) : (i += 1) f(i);", "for (i..n) |j| f(j);"), "new captures are fine")
    h.ok(not plausible("f(i);", "for (i..m) |j| f(j);"), "a new range end")
    h.ok(not plausible("return if (a > b) a else b;", "return @max(a, 1);"), "a value changed")
    h.ok(not plausible("return if (a > b) a else b;", "return @max(a, c);"), "another variable")
    h.ok(not plausible("return  a;", "return a;"), "only spacing")
    h.ok(not plausible("return a; // x", "return a; // y"), "only the comment")
    -- Found in a real project: compiles, but crashes instead of returning the error; and mere churn.
    h.ok(not plausible("var r = try std.ArrayList(u8).initCapacity(gpa, 5);", "var r = std.ArrayList(u8).initCapacity(gpa, 5) catch unreachable;"))
    h.ok(not plausible("const s: *S = @ptrCast(@alignCast(ctx));", "const s: *S = @alignCast(@ptrCast(ctx));"))
    h.ok(plausible("try std.testing.expectEqual(@as(usize, 3), n);", "try std.testing.expectEqual(3, n);"))
    -- Compiles, but panics where the loop didn't when the lengths differ.
    h.ok(not plausible("for (src, 0..) |c, i| dst[i] = c;", "@memcpy(dst, src);"))
    h.ok(plausible("for (src, 0..) |c, i| dst[i] = c;", "@memcpy(dst[0..src.len], src);"))
    h.ok(plausible("for (src, dst) |c, *d| d.* = c;", "@memcpy(dst, src);"), "the loop already needed equal lengths")
  end,

  the_models_line_is_found_by_its_text = function()
    local lines = util.lines(SOURCE)
    local fn = functions.find(lines)[2]
    h.eq(10, reviewer.locate(lines, fn, 10, 'const s = "{ not a block";'))
    h.eq(11, reviewer.locate(lines, fn, 10, "return s;"), "miscounted")
    h.eq(11, reviewer.locate(lines, fn, 0, "11: return s;"), "with its number")
    h.eq(nil, reviewer.locate(lines, fn, 5, "_ = self;"), "not in this function")
  end,

  learned_rewrites_keep_std_and_members_in_their_key = function()
    local max = fixes.pattern(fixes.REVIEW, "    return if (a > b) a else b; // larger")
    h.eq(max.key, fixes.pattern(fixes.REVIEW, "return if (x > y) x else y;").key)
    h.eq("return @max(y, x);", fixes.pattern(fixes.REVIEW, "return if (y > x) y else x;"):render(max:template("return @max(a, b);")))
    local copy = fixes.pattern(fixes.REVIEW, "std.mem.copy(u8, a, b);")
    h.eq(copy.key, fixes.pattern(fixes.REVIEW, "std.mem.copy(u8, x, y);").key)
    h.ok(copy.key ~= fixes.pattern(fixes.REVIEW, "foo.bar.baz(u8, x, y);").key)
    h.ok(copy.key ~= fixes.pattern(fixes.REVIEW, "std.mem.copy(u16, x, y);").key)
  end,

  learned_rewrites_apply_to_the_same_line_elsewhere = function()
    local store = fixes.store(nil)
    local pattern = fixes.pattern(fixes.REVIEW, "return if (a > b) a else b;")
    store:save(pattern.key, { template = pattern:template("return @max(a, b);"),
      reason = "`@max` picks the larger of " .. pattern:template("`a`") .. " and " .. pattern:template("`b`") .. "." })
    local found = reviewer.learned({ "fn f(x: u8, y: u8) u8 {", "    return if (x > y) x else y; // big", "}" }, store)
    h.eq(1, #found)
    h.eq(2, found[1].line)
    h.eq({ "    return @max(x, y); // big" }, found[1].candidates)
    h.eq("`@max` picks the larger of `x` and `y`.", found[1].reason)
    h.eq(fixes.REVIEW, found[1].key)
  end,

  an_edited_function_is_reviewed_and_the_rewrite_learned = function()
    setup()
    local source = "pub fn biggest(a: u32, b: u32) u32 {\n    _ = b;\n    return a;\n}\n"
    local edited = "pub fn biggest(a: u32, b: u32) u32 {\n    return if (a > b) a else b; // larger\n}\n"
    local review = vim.json.encode({ changes = {
      -- Wrong ones, which must not be shown: another value, and a builtin that doesn't exist.
      { line = 2, original = "return if (a > b) a else b;", replacement = "return @max(a, 1);", reason = "x" },
      { line = 2, original = "return if (a > b) a else b;", replacement = "return @maximum(a, b);", reason = "x" },
      { line = 9, original = "return if (a > b) a else b;", replacement = "return @max(a, b)", reason = "`@max` returns the larger of `a` and `b`." },
    } })
    local m = mock.install(setmetatable({}, { __index = function() return review end }))
    local ok, err = pcall(function()
      local buf = open(source)
      settled(buf)
      h.eq(0, #m.chats, "unedited code isn't reviewed")
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, util.lines(util.trim_end(edited)))
      settled(buf)
      h.eq(1, #m.chats)
      h.eq("reviewer", m.chats[1].model)
      h.has(m.requests[#m.requests].url, "http://mock-review/api/chat")
      h.has(m.chats[1].messages[2].content, "2:     return if (a > b) a else b; // larger")
      local title = "Did you mean: return @max(a, b); // larger"
      h.eq({ title .. "\n" .. reviewer.NOTE .. "\n`@max` returns the larger of `a` and `b`." }, messages(buf))
      vim.api.nvim_win_set_cursor(0, { 2, 0 })
      local tick = vim.api.nvim_buf_get_changedtick(buf)
      vim.lsp.buf.code_action({ apply = true, filter = function(a) return a.title == title end })
      h.ok(vim.wait(5000, function() return vim.api.nvim_buf_get_changedtick(buf) > tick end, 10), "applied")
      h.eq((util.trim_end(edited):gsub("if %(a > b%) a else b", "@max(a, b)")), table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n"))
      -- The same line in another file, not even edited, is rewritten without the model.
      local other = open("pub fn most(x: u8, y: u8) u8 {\n    return if (x > y) x else y;\n}\n", "other.zig")
      settled(other)
      h.eq({ "Did you mean: return @max(x, y);\n" .. reviewer.NOTE .. "\n`@max` returns the larger of `x` and `y`." }, messages(other))
      h.eq(1, #m.chats)
    end)
    mock.uninstall()
    if not ok then error(err, 0) end
  end,
}
