-- End to end, as in the editor: a Zig buffer, the in-process server attached, its diagnostics, and its
-- code actions taken through vim.lsp.buf.code_action.
local h = require("tests.helpers")
local util = require("zig-did-you-mean.util")
local learning = require("zig-did-you-mean.learning")
local goals = require("zig-did-you-mean.goals")
local server = require("zig-did-you-mean.server")
local ui = require("zig-did-you-mean.ui")
local mock = require("tests.mock_ollama")

local function setup()
  require("zig-did-you-mean").setup({ zig = h.zig, pick_ideas = false, plan_goals_ahead = false,
    progress_file = false, plans_dir = false, debounce = 50, ollama_url = "http://mock" })
  learning.set_progress(learning.new_progress(nil))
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

return {
  a_mistake_is_marked_and_taught_step_by_step = function()
    setup()
    local buf = open((h.fixture(h.fixtures .. "/ruby/or_equals.zig")))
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
    local text = h.fixture(h.fixtures .. "/ruby/or_equals.zig")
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
    local buf = open((h.fixture(h.fixtures .. "/ruby/string_eq.zig")))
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

  learning_mode_off_marks_only = function()
    setup()
    require("zig-did-you-mean.config").options.learning_mode = false
    local buf = open((h.fixture(h.fixtures .. "/ruby/or_equals.zig")))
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
