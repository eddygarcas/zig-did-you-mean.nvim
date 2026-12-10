-- Prints what a learner sees on a file: the diagnostics, and for each marked line the code actions
-- taken in turn with what each shows. Headless:
--   FILE=tests/fixtures/ruby/nil.zig nvim --headless -u tests/minimal_init.lua -c "luafile scripts/transcript.lua"
-- GOAL=1 also asks for goal steps (that calls Ollama: set OLLAMA_URL and MODEL, or the defaults).
local out = {}
local function say(s) out[#out + 1] = s end
local server = require("zig-did-you-mean.server")
local ui = require("zig-did-you-mean.ui")
local learning = require("zig-did-you-mean.learning")
require("zig-did-you-mean").setup({
  zig = vim.env.ZIG, progress_file = false, plans_dir = false, plan_goals_ahead = false,
  pick_ideas = vim.env.PICK == "1", ollama_url = vim.env.OLLAMA_URL, model = vim.env.MODEL,
})
learning.set_progress(learning.new_progress(nil))

local src = assert(vim.env.FILE, "FILE=path")
local text = table.concat(vim.fn.readfile(src), "\n")
text = text:gsub("// %-%-%-%- hidden from the model\n.*$", "")
local dir = vim.fn.tempname() .. "-transcript"
vim.fn.mkdir(dir, "p")
local path = dir .. "/" .. vim.fs.basename(src)
vim.fn.writefile(vim.split(text, "\n"), path)
vim.cmd.edit(path)
local buf = vim.api.nvim_get_current_buf()
vim.wait(10000, function() return #vim.lsp.get_clients({ bufnr = buf, name = server.NAME }) > 0 end)
local uri = vim.uri_from_bufnr(buf)
vim.wait(60000, function() return server.checked_version(uri) == vim.lsp.util.buf_versions[buf] and not server.busy(uri) end, 20)
vim.wait(5000, function() return not vim.tbl_isempty(vim.diagnostic.get(buf)) end, 20)

if vim.env.PICK == "1" then -- the model picks ideas in the background: wait for it
  local start = vim.uv.hrtime()
  vim.wait(300000, function()
    for _, f in ipairs(server.findings(uri)) do
      if not f.concept then return false end
    end
    return true
  end, 50)
  say(("(waited %.1f s for the model's pick)"):format((vim.uv.hrtime() - start) / 1e9))
end
say("== " .. src)
for i, l in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
  say(("%3d | %s"):format(i, l))
end
local client = vim.lsp.get_clients({ bufnr = buf, name = server.NAME })[1]
local function actions(line)
  local r = client:request_sync("textDocument/codeAction", { textDocument = { uri = uri },
    range = { start = { line = line - 1, character = 0 }, ["end"] = { line = line - 1, character = 0 } },
    context = { diagnostics = {} } }, 5000, buf)
  return r and r.result or {}
end
local function take(line, action, wait)
  vim.api.nvim_win_set_cursor(0, { line, 0 })
  local before = #ui.shown
  say(("-- code action on line %d: %q"):format(line, action.title))
  vim.lsp.buf.code_action({ apply = true, filter = function(a) return a.title == action.title end })
  vim.wait(wait or 10000, function() return #ui.shown > before end, 20)
  for _, l in ipairs(vim.split(ui.shown[#ui.shown] or "(nothing shown)", "\n")) do
    say("   | " .. l)
  end
end

local diags = vim.diagnostic.get(buf)
say(("-- %d diagnostic(s):"):format(#diags))
for _, d in ipairs(diags) do
  say(("   line %d, col %d-%d, %s: %s"):format(d.lnum + 1, d.col + 1, d.end_col, vim.diagnostic.severity[d.severity],
    d.message:gsub("\n", " / ")))
end
for _, d in ipairs(diags) do
  for _ = 1, 3 do
    local list = actions(d.lnum + 1)
    say("-- code actions offered: " .. table.concat(vim.tbl_map(function(a) return a.title end, list), " | "))
    local learn = vim.tbl_filter(function(a) return a.command.command == server.LEARN end, list)[1]
    if not learn then break end
    take(d.lnum + 1, learn)
  end
end
if vim.env.GOAL == "1" then
  local goals = require("zig-did-you-mean.goals")
  for _ = 1, tonumber(vim.env.GOAL_STEPS or 3) do
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local goal = goals.find(lines)[1]
    if not goal then break end
    local list = vim.tbl_filter(function(a) return a.command.command == server.GOAL end, actions(goal.line))
    if #list == 0 then break end
    local start = vim.uv.hrtime()
    take(goal.line, list[1], 900000)
    say(("   (%.1f s)"):format((vim.uv.hrtime() - start) / 1e9))
  end
end
io.stdout:write(table.concat(out, "\n") .. "\n")
vim.cmd("qa!")
