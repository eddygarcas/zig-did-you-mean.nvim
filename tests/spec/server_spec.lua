-- End to end, as in the editor: a Zig buffer, the in-process server attached, its diagnostics, and its
-- code actions taken through vim.lsp.buf.code_action.
local h = require("tests.helpers")
local util = require("zig-did-you-mean.util")
local learning = require("zig-did-you-mean.learning")
local goals = require("zig-did-you-mean.goals")
local server = require("zig-did-you-mean.server")
local ui = require("zig-did-you-mean.ui")
local mock = require("tests.mock_ollama")
local fixes = require("zig-did-you-mean.fixes")

local function setup()
  require("zig-did-you-mean").setup({ zig = h.zig, pick_ideas = false, plan_goals_ahead = false,
    progress_file = false, plans_dir = false, debounce = 50, ollama_url = "http://mock",
    suggest_fixes = false, fixes_file = false, check_outdated = false, suggest_current_way = false,
    review_edited = false })
  learning.set_progress(learning.new_progress(nil))
  fixes.set_shared(fixes.store(nil))
  server.forget_fixes()
  learning.forget()
  goals.forget()
  ui.shown = {}
end

--- Opens a copy of [text] as a .zig file in a new folder; returns the buffer once checked.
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

local function uri(buf)
  return vim.uri_from_bufnr(buf)
end

local function settled(buf)
  -- Neovim sends the change after a moment: wait for the check of this very text.
  h.ok(vim.wait(60000, function()
    return server.checked_version(uri(buf)) == vim.lsp.util.buf_versions[buf] and not server.busy(uri(buf))
  end, 20), "checked")
  vim.wait(50)
end

local function titles(buf, line)
  local client = vim.lsp.get_clients({ bufnr = buf, name = server.NAME })[1]
  local resp = client:request_sync("textDocument/codeAction", {
    textDocument = { uri = uri(buf) },
    range = { start = { line = line - 1, character = 0 }, ["end"] = { line = line - 1, character = 0 } },
    context = { diagnostics = {} },
  }, 5000, buf)
  return util.map(resp.result or {}, function(a) return a.title end)
end

--- Takes the code action titled [title] on [line], as the user would.
local function act(buf, line, title)
  vim.api.nvim_win_set_cursor(0, { line, 0 })
  local before = #ui.shown
  vim.lsp.buf.code_action({ apply = true, filter = function(a) return a.title == title end })
  h.ok(vim.wait(10000, function() return #ui.shown > before end, 10), "something shown for " .. title)
  return ui.shown[#ui.shown]
end

--- Takes the code action titled [title] on [line] that edits the buffer; returns the buffer's text then.
local function apply(buf, line, title)
  vim.api.nvim_win_set_cursor(0, { line, 0 })
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  vim.lsp.buf.code_action({ apply = true, filter = function(a) return a.title == title end })
  h.ok(vim.wait(10000, function() return vim.api.nvim_buf_get_changedtick(buf) > tick end, 10), "applied: " .. title)
  return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
end

--- The model's stand-in for fixes: each line fix answer in turn from [replies].
local function fix_model(replies)
  local n = 0
  return mock.install(setmetatable({}, { __index = function()
    return function()
      n = n + 1
      return { replacement = replies[math.min(n, #replies)], reason = "because" }
    end
  end }))
end

--- Waits until a fix was found for the mistake on [line].
local function fix_found(buf, line)
  h.ok(vim.wait(60000, function()
    for _, f in ipairs(server.findings(uri(buf))) do
      if f.line == line and f.fix then return true end
    end
    return false
  end, 20), "a fix was found")
  settled(buf)
end

local LENGTH = "pub fn count(items: []const i32) usize {\n    return items.length;\n}\n"

return {
  a_mistake_is_marked_and_taught_step_by_step = function()
    setup()
    local buf = open((h.fixture(h.fixtures .. "/habits/or_equals.zig")))
    settled(buf)
    local diags = vim.diagnostic.get(buf)
    h.eq(1, #diags)
    local d = diags[1]
    h.eq(vim.diagnostic.severity.ERROR, d.severity)
    local line = d.lnum + 1
    h.has(vim.api.nvim_buf_get_lines(buf, d.lnum, d.lnum + 1, false)[1], "||=")
    h.has(d.message, "Code action: a hint")
    h.eq({ "Give me a hint" }, titles(buf, line))
    h.has(act(buf, line, "Give me a hint"), "Which keyword gives a value to use when an optional is `null`?")
    h.eq({ "Explain the idea behind this" }, titles(buf, line))
    local idea = act(buf, line, "Explain the idea behind this")
    h.has(idea, "**Defaults come from `orelse`**")
    h.has(idea, "#Optionals)")
    h.eq({ "Show an example" }, titles(buf, line))
    h.has(act(buf, line, "Show an example"), "return x orelse 10;")
  end,

  fixing_it_alone_fades_the_help = function()
    setup()
    local text = h.fixture(h.fixtures .. "/habits/or_equals.zig")
    local buf = open(text)
    settled(buf)
    local d = vim.diagnostic.get(buf)[1]
    local broken = vim.api.nvim_buf_get_lines(buf, d.lnum, d.lnum + 1, false)[1]
    local concept = server.findings(uri(buf))[1].concept.id
    -- The learner fixes it: counted as fixed alone.
    local fixed = broken:gsub("(%w+) ||= (.-);", "%1 = %1 orelse %2;")
    vim.api.nvim_buf_set_lines(buf, d.lnum, d.lnum + 1, false, { fixed })
    settled(buf)
    h.eq({}, util.map(vim.diagnostic.get(buf), function(x) return x.message end), "fixed: " .. fixed)
    h.eq(1, learning.progress():fixed(concept))
    -- The same mistake again: a hint, the idea, then an example (no fix in this version anyway).
    vim.api.nvim_buf_set_lines(buf, d.lnum, d.lnum + 1, false, { broken })
    settled(buf)
    h.has(vim.diagnostic.get(buf)[1].message, "You fixed this once before.")
    vim.api.nvim_buf_set_lines(buf, d.lnum, d.lnum + 1, false, { fixed })
    settled(buf)
    vim.api.nvim_buf_set_lines(buf, d.lnum, d.lnum + 1, false, { broken })
    settled(buf)
    -- Twice: only the mark, and "I'm stuck".
    h.has(vim.diagnostic.get(buf)[1].message, "You fixed this 2 times before: you know this one.")
    h.eq({ "I'm stuck: give me a hint" }, titles(buf, d.lnum + 1))
    h.has(act(buf, d.lnum + 1, "I'm stuck: give me a hint"), "**Hint**")
    h.has(vim.diagnostic.get(buf)[1].message, "You fixed this once before.")
    h.eq({ "Explain the idea behind this" }, titles(buf, d.lnum + 1))
  end,

  a_syntax_error_hiding_a_mistake_does_not_count = function()
    setup()
    local buf = open((h.fixture(h.fixtures .. "/habits/string_eq.zig")))
    settled(buf)
    local d = vim.diagnostic.get(buf)[1]
    local concept = server.findings(uri(buf))[1].concept.id
    -- A new syntax error elsewhere (a missing semicolon) stops zig earlier: not a fix.
    vim.api.nvim_buf_set_lines(buf, 0, 0, false, { "const x = 1" })
    settled(buf)
    h.eq(0, learning.progress():fixed(concept))
    h.ok(d)
  end,

  unsaved_changes_are_checked = function()
    setup()
    local buf = open('pub fn f() u8 {\n    return 1;\n}\n')
    settled(buf)
    h.eq(0, #vim.diagnostic.get(buf))
    vim.api.nvim_buf_set_lines(buf, 1, 2, false, { "    return nil;" })
    settled(buf)
    local diags = vim.diagnostic.get(buf)
    h.eq(1, #diags)
    h.eq(1, diags[1].lnum)
    h.has(diags[1].message, "use of undeclared identifier 'nil'")
    h.eq('pub fn f() u8 {\n    return 1;\n}\n', h.read(vim.api.nvim_buf_get_name(buf)), "file on disk untouched")
  end,

  learning_mode_steps_from_a_hint_to_the_fix = function()
    setup()
    require("zig-did-you-mean.config").options.suggest_fixes = true
    local m = fix_model({ "    return items.len;" })
    local ok, err = pcall(function()
      local buf = open(LENGTH)
      settled(buf)
      -- Marked before the model has answered.
      h.has(vim.diagnostic.get(buf)[1].message, "no member named 'length'")
      fix_found(buf, 2)
      h.eq(1, #m.chats)
      h.ok(not vim.diagnostic.get(buf)[1].message:find("Did you mean", 1, true), "the mark doesn't give the fix away")
      h.eq({ "Give me a hint", "Don't suggest this again" }, titles(buf, 2), "no fix before the hints")
      act(buf, 2, "Give me a hint")
      h.has(act(buf, 2, "Explain the idea behind this"), "Code action again: the fix")
      h.eq({ "Did you mean: return items.len;", "Don't suggest this again" }, titles(buf, 2))
      h.eq((LENGTH:gsub("\n$", ""):gsub("items%.length", "items.len")), apply(buf, 2, "Did you mean: return items.len;"))
      -- The plugin's fix isn't the learner's: the help stays.
      settled(buf)
      h.eq({}, vim.diagnostic.get(buf))
      h.eq(0, learning.progress():fixed("slice-len"))
    end)
    mock.uninstall()
    if not ok then error(err, 0) end
  end,

  fixed_once_alone_the_last_step_is_an_example_not_the_fix = function()
    setup()
    require("zig-did-you-mean.config").options.suggest_fixes = true
    fix_model({ "    return items.len;" })
    local ok, err = pcall(function()
      learning.progress():solved_alone("slice-len")
      local buf = open(LENGTH)
      settled(buf)
      fix_found(buf, 2)
      act(buf, 2, "Give me a hint")
      h.has(act(buf, 2, "Explain the idea behind this"), "Code action again: an example")
      h.eq("Show an example", titles(buf, 2)[1])
      act(buf, 2, "Show an example")
      h.eq(LENGTH:gsub("\n$", ""), table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n"), "nothing changed")
    end)
    mock.uninstall()
    if not ok then error(err, 0) end
  end,

  learning_mode_off_offers_the_fix_and_dont_suggest_this_again = function()
    setup()
    local config = require("zig-did-you-mean.config")
    config.options.learning_mode = false
    config.options.suggest_fixes = true
    local m = fix_model({ "const x: u32 = 5;" })
    local ok, err = pcall(function()
      local source = "pub fn f() u32 {\n    let x: u32 = 5;\n    return x;\n}\n"
      local buf = open(source)
      settled(buf)
      fix_found(buf, 2)
      h.has(vim.diagnostic.get(buf)[1].message, "Did you mean: const x: u32 = 5;")
      h.eq({ "Did you mean: const x: u32 = 5;", "Don't suggest this again" }, titles(buf, 2))
      -- Rejected: gone here, and never offered again for the same mistake.
      vim.api.nvim_win_set_cursor(0, { 2, 0 })
      vim.lsp.buf.code_action({ apply = true, filter = function(a) return a.title == "Don't suggest this again" end })
      h.ok(vim.wait(5000, function() return #titles(buf, 2) == 0 end, 20), "rejected")
      h.ok(not vim.diagnostic.get(buf)[1].message:find("Did you mean", 1, true))
      local asked = #m.chats
      local other = open((source:gsub("x", "y")), "other.zig")
      settled(other)
      h.ok(vim.wait(30000, function() return #m.chats > asked and not server.busy(uri(other)) end, 20), "asked again")
      h.eq({}, titles(other, 2))
      -- Once more, with the rejection forgotten: applied as offered.
      server.forget_fixes()
      fixes.set_shared(fixes.store(nil))
      local third = open(source, "third.zig")
      settled(third)
      fix_found(third, 2)
      h.eq((source:gsub("let x", "const x"):gsub("\n$", "")), apply(third, 2, "Did you mean: const x: u32 = 5;"))
    end)
    mock.uninstall()
    if not ok then error(err, 0) end
  end,

  outdated_code_is_pointed_out_and_fixed = function()
    setup()
    h.outdated_lib() -- built once, where the server finds it
    local config = require("zig-did-you-mean.config")
    config.options.check_outdated = true
    config.options.suggest_fixes = true
    local m = fix_model({ 'return std.mem.print(b, "{d}", .{1});' })
    local ok, err = pcall(function()
      local source = 'const std = @import("std");\npub fn f(b: []u8) ![]u8 {\n    return std.fmt.bufPrint(b, "{d}", .{1});\n}\n'
      local buf = open(source)
      settled(buf)
      fix_found(buf, 3)
      local diags = vim.diagnostic.get(buf)
      h.eq(1, #diags)
      h.eq(vim.diagnostic.severity.INFO, diags[1].severity)
      h.ok(util.starts_with(diags[1].message, 'Did you mean: return std.mem.print('), diags[1].message)
      h.has(diags[1].message, "Outdated: Deprecated in favor of `mem.print`.")
      h.has(m.chats[1].messages[2].content, "This line compiles, but uses something the standard library marks as deprecated.")
      local title = 'Did you mean: return std.mem.print(b, "{d}", .{1});'
      h.eq({ title, "Don't suggest this again" }, titles(buf, 3))
      h.eq((source:gsub("std%.fmt%.bufPrint%(", "std.mem.print("):gsub("\n$", "")), apply(buf, 3, title))
      settled(buf)
      h.eq({}, vim.diagnostic.get(buf))
    end)
    mock.uninstall()
    if not ok then error(err, 0) end
  end,

  working_code_gets_the_current_way_without_the_model = function()
    setup()
    local config = require("zig-did-you-mean.config")
    config.options.suggest_current_way = true
    local m = mock.install({})
    local ok, err = pcall(function()
      local source = "pub fn f() [4]u8 {\n    var buf: [4]u8 = undefined;\n    for (&buf) |*b| b.* = 0; // clear\n    return buf;\n}\n"
      local buf = open(source)
      settled(buf)
      local diags = vim.diagnostic.get(buf)
      h.eq(1, #diags)
      h.eq(vim.diagnostic.severity.INFO, diags[1].severity)
      h.eq("Did you mean: @memset(&buf, 0); // clear\nFill memory with @memset instead of a loop.", diags[1].message)
      h.eq(0, #m.requests, "no model needed")
      local title = "Did you mean: @memset(&buf, 0); // clear"
      h.eq({ title, "Don't suggest this again" }, titles(buf, 3))
      h.eq((source:gsub("for %(&buf%) |%*b| b%.%* = 0;", "@memset(&buf, 0);"):gsub("\n$", "")), apply(buf, 3, title))
      settled(buf)
      h.eq({}, vim.diagnostic.get(buf))
      -- Rejected elsewhere: not offered again.
      local other = open((source:gsub("buf", "data")), "other.zig")
      settled(other)
      h.eq(1, #vim.diagnostic.get(other))
      vim.api.nvim_win_set_cursor(0, { 3, 0 })
      vim.lsp.buf.code_action({ apply = true, filter = function(a) return a.title == "Don't suggest this again" end })
      h.ok(vim.wait(5000, function() return #vim.diagnostic.get(other) == 0 end, 20), "rejected")
      local third = open((source:gsub("buf", "zone")), "third.zig")
      settled(third)
      h.eq({}, vim.diagnostic.get(third))
    end)
    mock.uninstall()
    if not ok then error(err, 0) end
  end,

  an_edit_since_drops_a_stale_fix = function()
    setup()
    require("zig-did-you-mean.config").options.suggest_fixes = true
    fix_model({ "    return items.len;" })
    local ok, err = pcall(function()
      local buf = open(LENGTH)
      settled(buf)
      fix_found(buf, 2)
      act(buf, 2, "Give me a hint")
      act(buf, 2, "Explain the idea behind this")
      h.eq("Did you mean: return items.len;", titles(buf, 2)[1])
      -- The line changes before zig has checked it again: the fix no longer fits and isn't offered.
      vim.api.nvim_buf_set_lines(buf, 1, 2, false, { "    return items.length + 0;" })
      h.ok(not vim.tbl_contains(titles(buf, 2), "Did you mean: return items.len;"), vim.inspect(titles(buf, 2)) .. vim.inspect(server.findings(uri(buf))[1].fix))
      h.ok(not vim.tbl_contains(titles(buf, 2), "Don't suggest this again"))
    end)
    mock.uninstall()
    if not ok then error(err, 0) end
  end,

  learning_mode_off_marks_only = function()
    setup()
    require("zig-did-you-mean.config").options.learning_mode = false
    local buf = open((h.fixture(h.fixtures .. "/habits/or_equals.zig")))
    settled(buf)
    local diags = vim.diagnostic.get(buf)
    h.eq(1, #diags)
    h.ok(not diags[1].message:find("Code action", 1, true))
    h.eq({}, titles(buf, diags[1].lnum + 1))
  end,

  goal_help_through_code_actions = function()
    setup()
    local m = mock.install({
      mock.plan({
        { "var total: i64 = 0;", "Start a running total at zero." },
        { "for (numbers) |n| total += n;", "Add each number, like numbers.each." },
        { "return total;", "Give back the total." },
      }),
    })
    local ok, err = pcall(function()
      local code = h.fixture(h.fixtures .. "/goals/sum.zig")
      local buf = open(util.trim_end(code) .. "\n")
      settled(buf)
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      local goal = goals.find(lines)[1]
      h.eq({ "Goal: what's my next step?" }, titles(buf, goal.line))
      local first = act(buf, goal.line, "Goal: what's my next step?")
      h.eq(1, #m.chats)
      h.has(first, "Start a running total at zero.")
      h.eq({ "Goal: show me the line" }, titles(buf, goal.line))
      local shown = act(buf, goal.line, "Goal: show me the line")
      h.has(shown, "After line " .. goal.line .. ":")
      h.has(shown, "var total: i64 = 0;")
    end)
    mock.uninstall()
    if not ok then error(err, 0) end
  end,

  ideas_are_picked_by_the_model_when_no_pattern_fits = function()
    setup()
    require("zig-did-you-mean.config").options.pick_ideas = true
    local m = mock.install({ { idea = "nil" }, { fits = true } })
    local ok, err = pcall(function()
      -- A mistake no pattern explains.
      local buf = open('pub fn f() ?u8 {\n    return none;\n}\n')
      settled(buf)
      h.ok(vim.wait(10000, function()
        local f = server.findings(uri(buf))[1]
        return f and f.concept ~= nil
      end), "picked")
      local f = server.findings(uri(buf))[1]
      h.eq("nil", f.concept.id)
      h.eq(true, f.picked_by_model)
      h.eq(2, #m.chats)
      h.has(m.chats[1].messages[2].content, "use of undeclared identifier 'none'")
      h.has(m.chats[1].messages[2].content, ">>     return none;")
      h.ok(vim.tbl_contains(m.chats[1].format.properties.idea.enum, "none"))
      act(buf, 2, "Give me a hint")
      h.has(act(buf, 2, "Explain the idea behind this"), "The model chose this idea")
    end)
    mock.uninstall()
    if not ok then error(err, 0) end
  end,

  goals_are_planned_ahead = function()
    setup()
    require("zig-did-you-mean.config").options.plan_goals_ahead = true
    local m = mock.install({
      mock.plan({
        { "var total: i64 = 0;", "Start a running total at zero." },
        { "for (numbers) |n| total += n;", "Add each number." },
        { "return total;", "Give back the total." },
      }),
    })
    local ok, err = pcall(function()
      local code = h.fixture(h.fixtures .. "/goals/sum.zig")
      local buf = open(util.trim_end(code) .. "\n")
      settled(buf)
      h.ok(vim.wait(60000, function() return #m.chats == 1 and not goals.is_planning() end, 20), "planned")
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      local goal = goals.find(lines)[1]
      h.ok(goals.cached(goal, goals.tests(lines, goal)), "the first step is ready")
    end)
    mock.uninstall()
    if not ok then error(err, 0) end
  end,
}
