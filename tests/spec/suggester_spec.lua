-- The fix finding of DidYouMeanTest.kt, ported: the real zig, and a stand-in for Ollama that answers
-- like the original test's scripted server (a line fix in turn from [replies], a whole function from
-- [function_reply]).
local h = require("tests.helpers")
local suggester = require("zig-did-you-mean.suggester")
local fixes = require("zig-did-you-mean.fixes")
local stdapi = require("zig-did-you-mean.stdapi")
local ollama = require("zig-did-you-mean.ollama")
local zigc = require("zig-did-you-mean.zig")
local util = require("zig-did-you-mean.util")
local mock = require("tests.mock_ollama")

local BROKEN = 'pub fn main() void {\n    var intro: [100]u8 = .{"0" ** intro.len};\n    _ = &intro;\n}'
local FIXED = (BROKEN:gsub('%.{"0" %*%* intro%.len}', "@splat('0')"))

--- Installs the stand-in: returns the mock (its .chats) and a table to set replies/function_reply in.
local function model(script)
  local requests = 0
  local router = function(body)
    local text = vim.inspect(body.messages)
    if text:find("Return the whole", 1, true) then
      return { ["function"] = script.function_reply or "", reason = "ArrayList takes the allocator in each call." }
    end
    requests = requests + 1
    local replies = script.replies
    return { replacement = replies[math.min(requests, #replies)], reason = "because" }
  end
  return mock.install(setmetatable({}, { __index = function() return router end }))
end

--- The fix for the first error of [source]: the suggestion (nil if none) and the source with it applied.
local function suggest(source, store, opts)
  opts = opts or {}
  return h.await(function()
    local zig = zigc.new(h.zig)
    local check = zig:check(source)
    local s = suggester.new({ zig = zig, std = stdapi.new(zig:std_dir()), ollama = ollama.new("http://mock", "m"),
      store = store, cancelled = opts.cancelled })
    local fix = s:suggest(source, check, check.errors[1])
    if not fix then return nil, nil end
    local lines = util.lines(source)
    local count = select(2, fix.original:gsub("\n", ""))
    h.eq(fix.original, util.join(lines, fix.line, fix.line + count))
    local out = vim.list_slice(lines, 1, fix.line - 1)
    vim.list_extend(out, util.lines(fix.replacement))
    vim.list_extend(out, vim.list_slice(lines, fix.line + count + 1, #lines))
    return fix, table.concat(out, "\n")
  end)
end

local function with_model(script, fn)
  local m = model(script)
  local ok, err = pcall(fn, m)
  mock.uninstall()
  if not ok then error(err, 0) end
end

return {
  suggestion_appears_and_applies = function()
    -- The first answer is stale Zig that no longer compiles, so it must be retried and never shown.
    with_model({ replies = { "var intro: [100]u8 = [_]u8{'0'} ** 100;", "var intro: [100]u8 = @splat('0');" } }, function(m)
      local fix, applied = suggest(BROKEN, fixes.store(nil))
      h.eq("Did you mean: var intro: [100]u8 = @splat('0');", suggester.title(fix))
      h.eq(FIXED, applied)
      h.eq(2, #m.chats)
      local system, user = m.chats[1].messages[1].content, m.chats[1].messages[2].content
      h.has(system, "You fix mistakes in Zig ")
      h.has(system, "ONLY the marked line")
      h.has(system, "`**` array repetition was REMOVED")
      h.has(user, "Compiler error:\n")
      h.has(user, 'Code (wrong line marked >>):\n   pub fn main() void {\n>>     var intro')
      h.eq({ "replacement", "reason" }, m.chats[1].format.required)
      h.has(m.chats[2].messages[4].content, "That still fails: ")
      h.has(m.chats[2].messages[4].content, "Try a different fix.")
      h.eq(0.4, m.chats[2].options.temperature)
    end)
  end,

  suggestion_appears_despite_syntax_errors = function()
    with_model({ replies = { "const x: u32 = 5;" } }, function()
      local source = "pub fn f() u32 {\n    let x: u32 = 5;\n    return x;\n}\n"
      local _, applied = suggest(source, fixes.store(nil))
      h.eq((source:gsub("let", "const")), applied)
    end)
  end,

  saved_fix_is_reused_for_other_names_without_the_model = function()
    with_model({ replies = { "var intro: [100]u8 = @splat('0');" } }, function(m)
      local store = fixes.store(nil)
      local _, applied = suggest(BROKEN, store)
      h.eq(FIXED, applied)
      h.eq(1, #m.chats)
      local _, other = suggest((BROKEN:gsub("intro", "init")), store)
      h.eq((FIXED:gsub("intro", "init")), other)
      h.eq(1, #m.chats, "the saved fix was used")
    end)
  end,

  rejected_fix_is_not_suggested_again = function()
    with_model({ replies = { "const x: u32 = 5;" } }, function(m)
      local store = fixes.store(nil)
      local source = "pub fn f() u32 {\n    let x: u32 = 5;\n    return x;\n}\n"
      local fix = suggest(source, store)
      local p = fixes.pattern(fix.error, fix.original)
      store:reject(p.key, p:template(fix.replacement))
      local asked = #m.chats
      -- The model keeps proposing it for the same mistake elsewhere, but it stays hidden.
      h.eq(nil, suggest((source:gsub("x", "y")), store))
      h.ok(#m.chats > asked, "the model was asked again")
    end)
  end,

  struct_field_fix_keeps_its_comma_and_comment = function()
    with_model({ replies = { "_pad: [3]u8 = @splat(0)" } }, function()
      local source = "const S = struct {\n    _pad: [3]u8 = [_]u8{0} ** 3, // zero padding\n};\npub fn f() S {\n    return .{};\n}\n"
      local fix, applied = suggest(source, fixes.store(nil))
      h.eq("Did you mean: _pad: [3]u8 = @splat(0), // zero padding", suggester.title(fix))
      h.eq((source:gsub("%[_%]u8{0} %*%* 3", "@splat(0)")), applied)
    end)
  end,

  container_that_kept_its_allocator_is_updated_without_the_model = function()
    with_model({ replies = { "x" } }, function(m)
      local source = table.concat({
        'const std = @import("std");',
        "const Row = struct { n: u32 };",
        "pub fn count(allocator: std.mem.Allocator) !usize {",
        "    var rows = try std.ArrayList(Row).init(allocator);",
        "    defer rows.deinit();",
        "    try rows.append(.{ .n = 1 });",
        "    return rows.items.len;",
        "}",
        "",
      }, "\n")
      local fixed = source:gsub("var rows = try std%.ArrayList%(Row%)%.init%(allocator%)", "var rows: std.ArrayList(Row) = .empty")
        :gsub("rows%.deinit%(%)", "rows.deinit(allocator)"):gsub("rows%.append%(%.{", "rows.append(allocator, .{")
      local fix, applied = suggest(source, fixes.store(nil))
      h.eq("Did you mean: rewrite count the current way (3 lines change)", suggester.title(fix))
      h.eq(fixed, applied)
      h.eq(0, #m.chats, "no model needed")
    end)
  end,

  whole_function_is_rewritten_when_no_one_line_fix_works = function()
    -- Through an alias the rules don't follow: one-line fixes fail, so the model rewrites the function.
    local script = {
      replies = { "var rows: Rows = .empty;" }, -- leaves allocator unused, so it's rejected
      -- The model leaves out the indentation; zig fmt puts it back.
      function_reply = table.concat({
        "pub fn count(allocator: std.mem.Allocator) !usize {",
        "var rows: Rows = .empty;",
        "defer rows.deinit(allocator);",
        "try rows.append(allocator, .{ .n = 1 });",
        "return rows.items.len;",
        "}",
      }, "\n"),
    }
    with_model(script, function(m)
      local source = table.concat({
        'const std = @import("std");',
        "const Row = struct { n: u32 };",
        "const Rows = std.ArrayList(Row);",
        "pub fn count(allocator: std.mem.Allocator) !usize {",
        "    var rows = try Rows.init(allocator);",
        "    defer rows.deinit();",
        "    try rows.append(.{ .n = 1 });",
        "    return rows.items.len;",
        "}",
        "",
      }, "\n")
      local fixed = source:gsub("var rows = try Rows%.init%(allocator%)", "var rows: Rows = .empty")
        :gsub("rows%.deinit%(%)", "rows.deinit(allocator)"):gsub("rows%.append%(%.{", "rows.append(allocator, .{")
      local fix, applied = suggest(source, fixes.store(nil))
      h.eq("Did you mean: rewrite count the current way (3 lines change)", suggester.title(fix))
      h.eq(fixed, applied)
      h.ok(#m.chats >= 4, "one-line fixes were tried first")
      local last = m.chats[#m.chats]
      h.has(last.messages[1].content, "Return the whole")
      h.has(last.messages[2].content, "Fixing only the marked line leaves: ")
      h.has(last.messages[2].content, "These lines use `rows` too")
      h.eq({ "function", "reason" }, last.format.required)
    end)
  end,

  an_edit_stops_the_search = function()
    with_model({ replies = { "var intro: [100]u8 = @splat('0');" } }, function(m)
      h.eq(nil, suggest(BROKEN, fixes.store(nil), { cancelled = function() return true end }))
      h.eq(0, #m.chats)
    end)
  end,
}
