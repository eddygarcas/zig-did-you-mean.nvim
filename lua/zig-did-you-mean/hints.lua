-- Hints while typing, for the language server (a port of TypingHintService.kt). Once typing stops for a
-- moment (typing_delay), the current name for an old one at the cursor is offered as a hint, a
-- diagnostic shown even in insert mode, with a code action that applies it; nothing changes unless it
-- is taken, and typing on hides it. With member_hints, after `std.mem.` the std members a small model's
-- guesses point to are offered the same way, and first in completion. Completion after `std.X.` lists
-- the members of your Zig's std (unless another server, such as ZLS, completes there already), and a
-- deprecated member's replacement under the old name. The model never holds up typing: it runs in the
-- background, and an answer for text or a cursor that has moved on is dropped.
local util = require("zig-did-you-mean.util")
local async = require("zig-did-you-mean.async")
local config = require("zig-did-you-mean.config")
local typing = require("zig-did-you-mean.typing")
local ollama = require("zig-did-you-mean.ollama")
local finish = require("zig-did-you-mean.finish")
local zls = require("zig-did-you-mean.zls")

local M = {}

M.NS = vim.api.nvim_create_namespace("zig-did-you-mean.hints")
-- Shown while typing, unlike other diagnostics: a hint is only worth it at the moment the name is typed.
vim.diagnostic.config({ update_in_insert = true, virtual_text = true }, M.NS)

local KIND = { Function = 3, Variable = 6, Struct = 22, Constant = 21 }
local LOAD_EVERY_MS = 60000

-- By document URI: { timer, hint, ranked, running }.
local state = {}
local last_load = 0

--- True while the learner is typing: hints follow characters typed, as the original's (tests replace it).
function M.typing_mode()
  return vim.api.nvim_get_mode().mode:sub(1, 1) == "i"
end

local function bufnr_of(uri)
  local b = vim.uri_to_bufnr(uri)
  return vim.api.nvim_buf_is_valid(b) and b or nil
end

local function of(uri)
  state[uri] = state[uri] or {}
  return state[uri]
end

--- The hint now shown for [uri], if any (for tests and code actions).
function M.hint(uri)
  return state[uri] and state[uri].hint
end

local function hide(uri)
  local s = state[uri]
  if not s or not s.hint then return end
  s.hint = nil
  local b = bufnr_of(uri)
  if b then vim.diagnostic.reset(M.NS, b) end
end

local function show(uri, bufnr, hint)
  of(uri).hint = hint
  vim.diagnostic.set(M.NS, bufnr, { {
    lnum = hint.line - 1,
    col = hint.start,
    end_col = hint.stop,
    severity = vim.diagnostic.severity.HINT,
    source = "zig-did-you-mean",
    message = hint.message,
  } })
end

--- The cursor of the current window: { row (1-based), col (byte, 0-based) } (tests replace it: outside
--- insert mode the cursor can't be past the line's end).
function M.position()
  return vim.api.nvim_win_get_cursor(0)
end

--- Where the cursor is in [uri]'s buffer, if that buffer is the current one: row (1-based), col (byte,
--- 0-based) and the line's text.
local function cursor(uri)
  local b = bufnr_of(uri)
  if not b or vim.api.nvim_get_current_buf() ~= b then return nil end
  local pos = M.position()
  local line = vim.api.nvim_buf_get_lines(b, pos[1] - 1, pos[1], false)[1]
  return b, pos[1], pos[2], line
end

--- Keeps the hints model loaded while member hints are on: they wait only briefly for an answer, too
--- briefly for a model to load.
local function warm()
  if not config.options.member_hints then return end
  local now = vim.uv.now()
  if now - last_load < LOAD_EVERY_MS and last_load > 0 then return end
  last_load = now
  async.run(function()
    local model = ollama.from_config("hints")
    pcall(model.load, model) -- problems show in the first real request
  end, function() end)
end

--- Looks for a hint at the cursor in [uri], whose server-side document is get_doc() (with .text and
--- .version); inside async.run, get_std() gives the std of the file's zig.
local function look(uri, get_doc, get_std, get_zig)
  local d = get_doc()
  if not d or not config.options.typing_hints or not M.typing_mode() then return end
  local bufnr, row, col, line = cursor(uri)
  if not bufnr then return end
  local text, version = d.text, d.version
  local lines = util.lines(text)
  -- A change not yet sent: its own pause comes.
  if lines[row] ~= line then return end
  local before = line:sub(1, col)
  local s = of(uri)
  s.running = (s.running or 0) + 1
  async.run(function()
    local std = get_std()
    local function stale()
      local cur = get_doc()
      if not cur or cur.version ~= version then return true end
      local b, r, c = cursor(uri)
      return b ~= bufnr or r ~= row or c ~= col
    end
    local hint = typing.find(before, text, std)
    if hint then
      if stale() then return end
      hint.line, hint.kind, hint.version = row, "rename", version
      hint.message = typing.rename_message(hint)
      show(uri, bufnr, hint)
      return
    end
    -- An unfinished call or assignment: the ways zig accepts to finish it.
    local zig = config.options.finish_lines and get_zig and get_zig() or nil
    if zig and finish.unfinished(before, line:sub(col + 1)) then
      local model = config.options.member_hints and ollama.from_config("hints") or nil
      local file = vim.uri_to_fname(uri)
      local found = finish.find(zig, text, row, col, model, stale, function(r, k) return zls.ask(file, text, r, k) end)
      if #found == 0 or stale() then return end
      s.finish = { line = row, col = col, version = version, found = found }
      show(uri, bufnr, {
        kind = "finish", line = row, start = 0, stop = #line, version = version, found = found,
        message = finish.message(found, zig:lib_dir()),
      })
      return
    end
    if not (config.options.member_hints and std) then return end
    local target = typing.target(before, text)
    if not target then return end
    local caret = col
    for i = 1, row - 1 do
      caret = caret + #lines[i] + 1
    end
    local options = typing.members(target, text, caret, std, ollama.from_config("hints"), stale)
    if #options == 0 or stale() then return end
    s.ranked = { line = row, start = target.start, owner = target.owner, options = options }
    -- Nothing to offer if the only option is what is typed already.
    if #options == 1 and options[1].name == target.typed then return end
    show(uri, bufnr, {
      kind = "members", line = row, start = target.start, stop = target.start + #target.typed, old = target.typed,
      target = target, options = options, version = version, message = typing.members_message(target, options),
    })
  end, function(err)
    s.running = s.running - 1
    if err then M.last_error = err end
  end)
end

--- The document changed: the hint goes, and the pause before the next one starts again.
function M.changed(uri, get_doc, get_std, get_zig)
  hide(uri)
  if not config.options.typing_hints then return end
  warm()
  local s = of(uri)
  if s.timer then s.timer:stop() else s.timer = vim.uv.new_timer() end
  -- Waiting from now until look has started what it starts (the timer's callback runs a moment later).
  s.waiting = true
  s.timer:start(math.max(1, config.options.typing_delay), 0, vim.schedule_wrap(function()
    local ok, err = pcall(look, uri, get_doc, get_std, get_zig)
    s.waiting = false
    if not ok then M.last_error = err end
  end))
end

--- Whether a hint is being looked for in [uri] (for tests, and completion's isIncomplete).
function M.pending(uri)
  local s = state[uri]
  if not s then return false end
  return s.waiting or (s.running or 0) > 0
end

function M.forget(uri)
  local s = state[uri]
  if s and s.timer then
    s.timer:stop()
    s.timer:close()
  end
  hide(uri)
  state[uri] = nil
end

function M.reset()
  for uri in pairs(state) do
    M.forget(uri)
  end
  state, last_load = {}, 0
end

--- The edit replacing columns [start]..[stop] of [line] (1-based) with [text], if [version] is still the
--- document's.
local function edit(uri, version, line, start, stop, text)
  return {
    documentChanges = { {
      textDocument = { uri = uri, version = version },
      edits = { { range = { start = { line = line - 1, character = start }, ["end"] = { line = line - 1, character = stop } },
        newText = text } },
    } },
  }
end

--- The hint's code actions, when lines [from]..[to] hold it.
function M.code_actions(uri, from, to)
  local hint = M.hint(uri)
  if not hint or hint.line < from or hint.line > to then return {} end
  local out = {}
  if hint.kind == "finish" then
    for i, f in ipairs(hint.found) do
      out[#out + 1] = { title = "Finish: " .. util.trim(f.line), kind = "quickfix", isPreferred = i == 1,
        edit = edit(uri, hint.version, hint.line, 0, hint.stop, f.line) }
    end
  elseif hint.kind == "rename" then
    local title = "Did you mean: " .. hint.new
    out[1] = { title = title, kind = "quickfix", isPreferred = true,
      edit = edit(uri, hint.version, hint.line, hint.start, hint.stop, hint.new) }
  else
    for i, option in ipairs(hint.options) do
      if option.name ~= hint.old then
        out[#out + 1] = {
          title = "Did you mean: " .. hint.target.owner .. "." .. option.name .. (option.was and (" (not " .. option.was .. ")") or ""),
          kind = "quickfix", isPreferred = i == 1,
          edit = edit(uri, hint.version, hint.line, hint.start, hint.stop, option.name),
        }
      end
    end
  end
  return out
end

local function kind_of(signature)
  local s = signature:gsub("^pub%s+", "")
  if s:match("^inline%s+fn%f[%W]") or s:match("^fn%f[%W]") or s:match("^export%s+fn%f[%W]") then return KIND.Function end
  if s:match("^var%f[%W]") then return KIND.Variable end
  local name = s:match("^const%s+([%w_]+)")
  if name and name:match("^%u") then return KIND.Struct end
  return KIND.Constant
end

--- Inside async.run: the completion list at [pos] (LSP, 0-based) of the document [d] (with .text).
--- [others] is true when another server completes in this buffer too (ZLS): then only what it can't
--- offer is listed, so nothing shows twice: the model's picks, and replacements for deprecated members.
function M.completion(uri, d, pos, get_std, others)
  local empty = { isIncomplete = false, items = {} }
  if not config.options.typing_hints then return empty end
  local line = util.lines(d.text)[pos.line + 1]
  if not line then return empty end
  local fin = state[uri] and state[uri].finish
  if fin and fin.line == pos.line + 1 and fin.col <= pos.character and fin.version == d.version then
    -- Ways to finish this line, checked by zig: they replace what was typed of the last word on.
    local word = line:sub(1, pos.character):match("[%w_]*$")
    local from = pos.character - #word
    local items = {}
    for i, f in ipairs(fin.found) do
      local tail = f.line:sub(from + 1)
      items[#items + 1] = {
        label = util.trim(f.line), kind = 15, sortText = ("0%02d"):format(i), preselect = i == 1,
        filterText = tail, insertTextFormat = 1,
        labelDetails = { description = f.checked and "checked by zig" or "finish" },
        textEdit = { range = { start = { line = pos.line, character = from }, ["end"] = { line = pos.line, character = #line } },
          newText = tail },
      }
    end
    return { isIncomplete = false, items = items }
  end
  local before = line:sub(1, pos.character)
  local target = typing.target(before, d.text)
  if not target then return empty end
  local std = get_std()
  if not std then return empty end
  local current, deprecated = std:current_members(target.path)
  if not current then return empty end
  local function range()
    return { start = { line = pos.line, character = target.start }, ["end"] = { line = pos.line, character = pos.character } }
  end
  local items, listed, listed_was = {}, {}, {}
  local function item(name, signature, sort, extra)
    local it = {
      label = name,
      kind = kind_of(signature),
      detail = signature,
      sortText = sort,
      insertTextFormat = 1,
      textEdit = { range = range(), newText = name },
    }
    return vim.tbl_extend("force", it, extra or {})
  end
  -- The model's picks for this spot, if the last pause found some: first.
  local s = state[uri]
  local ranked = s and s.ranked
  if ranked and ranked.line == pos.line + 1 and ranked.start == target.start and ranked.owner == target.owner then
    for i, o in ipairs(ranked.options) do
      if util.starts_with(o.name:lower(), target.typed:lower()) or (o.was and util.starts_with(o.was:lower(), target.typed:lower())) then
        listed[o.name] = true
        if o.was then listed_was[o.was] = true end
        items[#items + 1] = item(o.name, o.signature, ("0%02d"):format(i), {
          labelDetails = { detail = o.was and ("  (not " .. o.was .. ")") or nil, description = "did you mean" },
          filterText = o.was or o.name,
          preselect = i == 1,
        })
      end
    end
  end
  -- A deprecated member, under its own name, brings what std names instead: after the members, as it
  -- only matters once the old name is typed (completion menus filter the list they got at the dot).
  local by_name = {}
  for _, m in ipairs(current) do
    by_name[m[1]] = m[2]
  end
  local old = vim.tbl_keys(deprecated)
  table.sort(old)
  for _, name in ipairs(old) do
    local instead = deprecated[name]
    if instead and by_name[instead] and not listed_was[name] then
      items[#items + 1] = item(instead, by_name[instead], "3" .. name, {
        labelDetails = { detail = "  (not " .. name .. ")", description = "did you mean" },
        filterText = name,
        documentation = { kind = "markdown", value = "Did you mean " .. target.owner .. "." .. instead .. "? Your Zig's std marks `"
          .. name .. "` as deprecated." },
      })
    end
  end
  if not others then
    for _, m in ipairs(current) do
      if not listed[m[1]] and not util.starts_with(m[1], "test") then items[#items + 1] = item(m[1], m[2], "2" .. m[1]) end
    end
  end
  -- While the model's picks for here may still come, ask again on the next character.
  return { isIncomplete = config.options.member_hints and M.pending(uri) or false, items = items }
end

return M
