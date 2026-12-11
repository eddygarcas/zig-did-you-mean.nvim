-- Prints what a learner sees on a file: the diagnostics, and for each marked line the code actions
-- taken in turn with what each shows. Headless:
--   FILE=tests/fixtures/habits/nil.zig nvim --headless -u tests/minimal_init.lua -c "luafile scripts/transcript.lua"
-- GOAL=1 also asks for goal steps, FIX=1 looks for fixes and PICK=1 lets the model pick ideas (these call
-- Ollama: set OLLAMA_URL and MODEL, or the defaults). MOCK_FIX="<line>" stands in for the model with
-- that answer to every fix question.
-- EDIT='<n>:<text>' replaces line n once the file is checked, as the learner would: an edited function
-- is reviewed by the model (REVIEW_URL and REVIEW_MODEL, else the shared ones; REVIEW=0 turns it off).
-- TYPE='<text>' types text at the end of line LINE (default: the last line) and waits for the typing
-- pause: the hint there, its code actions and the completion items at the cursor. MEMBERS=1 asks the
-- hints model (HINTS_URL, HINTS_MODEL) for the member after `std.X.`.
local out = {}
local function say(s) out[#out + 1] = s end
local server = require("zig-did-you-mean.server")
local ui = require("zig-did-you-mean.ui")
local learning = require("zig-did-you-mean.learning")
require("zig-did-you-mean").setup({
  zig = vim.env.ZIG, progress_file = false, plans_dir = false, plan_goals_ahead = false,
  pick_ideas = vim.env.PICK == "1", ollama_url = vim.env.OLLAMA_URL, model = vim.env.MODEL,
  suggest_fixes = vim.env.FIX == "1" or vim.env.MOCK_FIX ~= nil, fixes_file = false,
  review_edited = vim.env.REVIEW ~= "0", review = { url = vim.env.REVIEW_URL, model = vim.env.REVIEW_MODEL },
  member_hints = vim.env.MEMBERS == "1", hints = { url = vim.env.HINTS_URL, model = vim.env.HINTS_MODEL },
})
if vim.env.MOCK_FIX then
  local ollama = require("zig-did-you-mean.ollama")
  ollama.transport = function(url, _, _, cb)
    if url:match("/api/show$") then return cb(nil, 200, '{"capabilities":["completion"]}') end
    cb(nil, 200, vim.json.encode({ message = { content = vim.json.encode({ replacement = vim.env.MOCK_FIX, reason = "(mock model)" }) } }))
  end
end
learning.set_progress(learning.new_progress(nil))
-- SHOW_MODEL=1 prints what the model answered (to /api/chat), at the end.
local answers = {}
if vim.env.SHOW_MODEL == "1" then
  local ollama = require("zig-did-you-mean.ollama")
  local transport = ollama.transport
  ollama.transport = function(url, body, timeout, cb)
    transport(url, body, timeout, function(err, status, text)
      if url:match("/api/chat$") then
        local ok, reply = pcall(vim.json.decode, text or "")
        answers[#answers + 1] = ok and type(reply) == "table" and reply.message and reply.message.content or tostring(err or text)
      end
      cb(err, status, text)
    end)
  end
end

local src = assert(vim.env.FILE, "FILE=path")
local text = table.concat(vim.fn.readfile(src), "\n")
text = text:gsub("// %-%-%-%- hidden from the model\n.*$", "")
local dir = vim.fn.tempname() .. "-transcript"
vim.fn.mkdir(dir, "p")
local path = dir .. "/" .. vim.fs.basename(src)
vim.fn.writefile(vim.split(text, "\n"), path)
vim.cmd.edit(path)
local opened = vim.uv.hrtime()
local buf = vim.api.nvim_get_current_buf()
vim.wait(10000, function() return #vim.lsp.get_clients({ bufnr = buf, name = server.NAME }) > 0 end)
local uri = vim.uri_from_bufnr(buf)
local function settle(timeout)
  vim.wait(timeout or 60000, function() return server.checked_version(uri) == vim.lsp.util.buf_versions[buf] and not server.busy(uri) end, 20)
end
settle()
-- The outdated-code check needs a copy of std, made once per zig: the file is checked again once it is.
if server.building_outdated() then
  local start = vim.uv.hrtime()
  vim.wait(900000, function() return not server.building_outdated() end, 100)
  vim.wait(200)
  settle()
  say(("(made the std copy for the outdated-code check in %.1f s)"):format((vim.uv.hrtime() - start) / 1e9))
end
if vim.env.EDIT then
  local n, new = vim.env.EDIT:match("^(%d+):(.*)$")
  vim.api.nvim_buf_set_lines(buf, tonumber(n) - 1, tonumber(n), false, { new })
  local start = vim.uv.hrtime()
  vim.wait(200)
  settle(900000)
  say(("(edited line %s; the check and the review took %.1f s)"):format(n, (vim.uv.hrtime() - start) / 1e9))
end
vim.wait(5000, function() return not vim.tbl_isempty(vim.diagnostic.get(buf)) end, 20)

if vim.env.FIX == "1" or vim.env.MOCK_FIX then -- fixes are looked for in the background: wait for it
  vim.wait(900000, function() return not server.busy(uri) end, 50)
  say(("(the check and the fix search took %.1f s from opening the file)"):format((vim.uv.hrtime() - opened) / 1e9))
end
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
local function buffer()
  for i, l in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    say(("%3d | %s"):format(i, l))
  end
end
local function take(line, action, wait)
  if action.title:match("^Did you mean") then -- the fix: it edits the buffer
    vim.api.nvim_win_set_cursor(0, { line, 0 })
    local tick = vim.api.nvim_buf_get_changedtick(buf)
    say(("-- code action on line %d: %q"):format(line, action.title))
    vim.lsp.buf.code_action({ apply = true, filter = function(a) return a.title == action.title end })
    vim.wait(10000, function() return vim.api.nvim_buf_get_changedtick(buf) > tick end, 20)
    say("-- the buffer after it:")
    buffer()
    vim.wait(60000, function() return server.checked_version(uri) == vim.lsp.util.buf_versions[buf] and not server.busy(uri) end, 20)
    say(("-- diagnostics now: %d"):format(#vim.diagnostic.get(buf)))
    return true
  end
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
    local learn = vim.tbl_filter(function(a) return a.command and a.command.command == server.LEARN end, list)[1]
    if not learn then break end
    if take(d.lnum + 1, learn) then break end
  end
end
if vim.env.TYPE then
  local hints = require("zig-did-you-mean.hints")
  local count = vim.api.nvim_buf_line_count(buf)
  local n = tonumber(vim.env.LINE or count)
  local old = vim.api.nvim_buf_get_lines(buf, n - 1, n, false)[1]
  local new = old .. vim.env.TYPE
  -- As in insert mode: the cursor right after what was typed.
  hints.typing_mode = function() return true end
  hints.position = function() return { n, #new } end
  vim.api.nvim_buf_set_lines(buf, n - 1, n, false, { new })
  local start = vim.uv.hrtime()
  vim.wait(300)
  vim.wait(60000, function()
    return server.checked_version(uri) == vim.lsp.util.buf_versions[buf] and not hints.pending(uri)
  end, 20)
  say(("-- typed %q at the end of line %d; the pause and the hint took %.1f s:"):format(vim.env.TYPE, n,
    (vim.uv.hrtime() - start) / 1e9))
  say(("%3d | %s"):format(n, new))
  local shown = vim.diagnostic.get(buf, { namespace = hints.NS })
  if #shown == 0 then say("   (no hint)") end
  for _, d in ipairs(shown) do
    say(("   hint at line %d, col %d-%d: %s"):format(d.lnum + 1, d.col + 1, d.end_col, d.message))
  end
  vim.api.nvim_win_set_cursor(0, { n, 0 })
  local offered = vim.tbl_filter(function(a) return a.edit and a.title:match("^Did you mean") end, actions(n))
  say("-- code actions offered: " .. table.concat(vim.tbl_map(function(a) return a.title end, offered), " | "))
  local r = client:request_sync("textDocument/completion", { textDocument = { uri = uri },
    position = { line = n - 1, character = #new } }, 10000, buf)
  local result = r and r.result or { items = {} }
  table.sort(result.items, function(a, b) return (a.sortText or a.label) < (b.sortText or b.label) end)
  local kinds = vim.lsp.protocol.CompletionItemKind
  say(("-- completion at the cursor: %d items (isIncomplete = %s); the first 12:"):format(#result.items,
    tostring(result.isIncomplete)))
  for k = 1, math.min(12, #result.items) do
    local it = result.items[k]
    local e = it.textEdit
    say(("   %-16s %-22s %-9s filter %-16s edit %d:%d-%d:%d -> %q   %s"):format(it.label,
      it.labelDetails and it.labelDetails.detail or "", kinds[it.kind] or "?", it.filterText or it.label,
      e.range.start.line + 1, e.range.start.character, e.range["end"].line + 1, e.range["end"].character, e.newText,
      (it.detail or ""):sub(1, 60)))
  end
end
if vim.env.GOAL == "1" then
  local goals = require("zig-did-you-mean.goals")
  for _ = 1, tonumber(vim.env.GOAL_STEPS or 3) do
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local goal = goals.find(lines)[1]
    if not goal then break end
    local list = vim.tbl_filter(function(a) return a.command and a.command.command == server.GOAL end, actions(goal.line))
    if #list == 0 then break end
    local start = vim.uv.hrtime()
    take(goal.line, list[1], 900000)
    say(("   (%.1f s)"):format((vim.uv.hrtime() - start) / 1e9))
  end
end
for i, a in ipairs(answers) do
  say(("-- the model's answer %d: %s"):format(i, a))
end
io.stdout:write(table.concat(out, "\n") .. "\n")
vim.cmd("qa!")
