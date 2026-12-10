-- Hints while typing (a port of TypingHints.kt and MemberHints.kt). "Did you mean" for an old name at
-- the cursor, before anything compiles: from the renames migrations.lua knows, and from what the
-- user's own std marks as deprecated in favor of something else; and after `std.mem.` (or a start of a
-- name after it), the members std really has, in the order a small model's guesses point to. Only names
-- the user's std really has are suggested; nothing a model invents is ever shown.
-- Columns are 0-based byte offsets into the line, ends exclusive (as LSP positions in utf-8).
local util = require("zig-did-you-mean.util")
local migrations = require("zig-did-you-mean.migrations")

local M = {}

local function is_ident(c)
  return c ~= nil and c ~= "" and c:match("^[%w_]$") ~= nil
end

--- Whether [code] (a line up to the cursor) ends inside a string or char literal.
local function in_string(code)
  local quote
  local i = 1
  while i <= #code do
    local c = code:sub(i, i)
    if quote and c == "\\" then
      i = i + 1
    elseif quote and c == quote then
      quote = nil
    elseif not quote and (c == '"' or c == "'") then
      quote = c
    end
    i = i + 1
  end
  -- A `\\` multiline string line is a string to its end.
  return quote ~= nil or util.starts_with((code:gsub("^%s+", "")), "\\\\")
end

--- Whether [name] is dotted identifiers: `std.mem.trimStart`.
local function is_chain(name, min_parts)
  local parts = vim.split(name, ".", { plain = true })
  if #parts < (min_parts or 1) then return false end
  for _, p in ipairs(parts) do
    if not p:match("^[%a_][%w_]*$") then return false end
  end
  return true
end

--- `std.mem.trimStart(` -> `mem.trimStart`; nil for builtins and other code.
local function std_path(name)
  if not util.starts_with(name, "std.") then return nil end
  local path = name:sub(5):gsub("%(.*$", ""):gsub("%.+$", "")
  if path:match("^[%w_]+$") or (path ~= "" and is_chain(path)) then return path end
  return nil
end

--- `const mem = std.mem;` in [source], for [first] = "mem".
local function aliased(source, first)
  for name, target in source:gmatch("%f[%w_]const%s+([%a_][%w_]*)%s*=%s*std%.([%a_][%w_]*)%s*;") do
    if name == first and target == first then return true end
  end
  return false
end

--- [r]'s new name, or what std deprecated it for since; nil if std doesn't have it or still has the old one.
local function current(r, std)
  local old_path, new_path = std_path(r.old), std_path(r.new)
  if old_path and std and std:has(old_path) and std:deprecation(old_path) == nil then return nil end
  if not new_path then return r.new end
  if not std or not std:has(new_path) then return nil end
  local newer = std:replacement(new_path)
  if not newer then return r.new end
  return migrations.replace(r.new, "std." .. new_path, newer)
end

local function renamed(code, std)
  for _, r in ipairs(migrations.typing()) do
    -- Right at the cursor, or followed by the one character that ended the name.
    local stop
    if util.ends_with(code, r.old) then
      stop = #code
    elseif is_ident(r.old:sub(-1)) and #code > 0 and not is_ident(code:sub(-1)) and util.ends_with(code:sub(1, -2), r.old) then
      stop = #code - 1
    end
    if stop then
      local start = stop - #r.old
      local prev = start > 0 and code:sub(start, start) or ""
      local glued = not util.starts_with(r.old, ".") and start > 0 and (is_ident(prev) or prev == "." or prev == "@")
      if not glued then
        local new = current(r, std)
        if new then return { start = start, stop = stop, old = r.old, new = new, note = r.note } end
      end
    end
  end
  return nil
end

--- A dotted name ending at the cursor, or just before the one character that ended it: its text and
--- 0-based start; nil if there is none (or it follows `@` or another name's dot).
local function chain_at_end(code)
  local body = code
  local last = code:sub(-1)
  if last ~= "" and ("(.;,) "):find(last, 1, true) then body = code:sub(1, -2) end
  local run = body:match("[%w_%.]+$")
  if not run then return nil end
  local start = #body - #run
  if start > 0 and body:sub(start, start) == "@" then return nil end
  if not is_chain(run, 2) then return nil end
  return run, start
end

--- `std.mem.indexOf` (or `mem.indexOf` after `const mem = std.mem;`) that std deprecates in favor of another name.
local function deprecated(code, source, std)
  if not std then return nil end
  local chain, start = chain_at_end(code)
  if not chain then return nil end
  local first = chain:match("^[^.]+")
  local path
  if first == "std" then
    path = chain:sub(5)
  elseif aliased(source, first) then
    path = chain
  else
    return nil
  end
  local newer = std:replacement(path)
  if not newer then return nil end
  local new = newer
  if first ~= "std" then
    local short = newer:gsub("^std%.", "")
    if util.starts_with(short, first .. ".") then new = short end
  end
  if new == chain then return nil end
  return { start = start, stop = start + #chain, old = chain, new = new }
end

--- The hint for [before], the line up to the cursor, in the file [source]: { start, stop, old, new,
--- note } (replace columns start..stop, which hold old, with new); nil if there is none or the cursor is
--- in a comment or a string.
function M.find(before, source, std)
  local code, comment = util.split_comment(before)
  if comment or in_string(code) then return nil end
  return renamed(code, std) or deprecated(code, source, std)
end

--- The cursor follows [owner] (as the code spells it, `std.mem` or `mem`) and a dot, then [typed], the
--- part of the member name typed so far, which starts at column [start]: { owner, path, typed, start }.
function M.target(before, source)
  local code, comment = util.split_comment(before)
  if comment then return nil end
  local typed = code:match("[%w_]*$")
  local rest = code:sub(1, #code - #typed)
  if not util.ends_with(rest, ".") then return nil end
  rest = rest:sub(1, -2)
  local owner = rest:match("[%w_%.]+$")
  if not owner then return nil end
  local at = #rest - #owner
  if at > 0 and rest:sub(at, at) == "@" then return nil end
  if not is_chain(owner) then return nil end
  local first = owner:match("^[^.]+")
  local path
  if first == "std" and owner ~= "std" then
    path = owner:sub(5)
  elseif first ~= "std" and aliased(source, first) then
    path = owner
  else
    return nil
  end
  return { owner = owner, path = path, typed = typed, start = #code - #typed }
end

--- The words of a name: alignForward -> align, forward (short ones left out).
local function words(name)
  local out = {}
  local spaced = name:gsub("([a-z0-9])([A-Z])", "%1_%2")
  for w in spaced:gmatch("[^_]+") do
    if #w >= 3 then out[w:lower()] = true end
  end
  return out
end

--- 1 for the same name, toward 0 the more edits apart.
local function similarity(a, b)
  local x, y = a:lower(), b:lower()
  local d = {}
  for j = 0, #y do
    d[j] = j
  end
  for i = 1, #x do
    local prev = d[0]
    d[0] = i
    for j = 1, #y do
      local tmp = d[j]
      d[j] = math.min(d[j] + 1, d[j - 1] + 1, prev + (x:sub(i, i) == y:sub(j, j) and 0 or 1))
      prev = tmp
    end
  end
  return 1 - d[#y] / math.max(1, #x, #y)
end

local function starts_with_ci(s, prefix)
  return s:sub(1, #prefix):lower() == prefix:lower()
end

--- Up to [max] (4) of [members] ({ name, signature }, current ones) the [guesses] point to, as { name,
--- signature, was }: the guess itself if it is one, its replacement if it is deprecated (from
--- [deprecated], name -> replacement or false), else the members sharing most words with it, then the
--- closest spelled. Only members starting with [typed] count, if anything is typed.
function M.rank(guesses, members, deprecated, typed, max)
  max = max or 4
  local pool = util.filter(members, function(m) return starts_with_ci(m[1], typed) and not util.starts_with(m[1], "test") end)
  if #pool == 0 then return {} end
  local by_name = {}
  for _, m in ipairs(members) do
    if by_name[m[1]] == nil then by_name[m[1]] = m[2] end
  end
  local out, taken = {}, {}
  local function put(option)
    if not taken[option.name] then
      taken[option.name] = true
      out[#out + 1] = option
    end
  end
  local names = {}
  for _, g in ipairs(guesses) do
    local name = g:match("^[%a_][%w_]*")
    if name then names[#names + 1] = name end
  end
  for _, guess in ipairs(util.unique(names)) do
    local exact = by_name[guess]
    local replacement = deprecated and deprecated[guess]
    if exact and starts_with_ci(guess, typed) then
      put({ name = guess, signature = exact })
    elseif replacement and by_name[replacement] then
      put({ name = replacement, signature = by_name[replacement], was = guess })
    else
      local w = words(guess)
      local best = 0
      local scored = {}
      for i, m in ipairs(pool) do
        local n = 0
        for word in pairs(words(m[1])) do
          if w[word] then n = n + 1 end
        end
        scored[#scored + 1] = { m = m, score = n, i = i }
        best = math.max(best, n)
      end
      -- A guess sharing no word with any member says nothing about which one is meant.
      if not (best == 0 and typed == "") then
        local top = util.filter(scored, function(s) return s.score == best end)
        for _, s in ipairs(top) do
          s.sim = similarity(guess, s.m[1])
        end
        table.sort(top, function(a, b)
          if a.sim ~= b.sim then return a.sim > b.sim end
          return a.i < b.i
        end)
        for k = 1, math.min(2, #top) do
          put({ name = top[k].m[1], signature = top[k].m[2] })
        end
      end
    end
  end
  return vim.list_slice(out, 1, max)
end

--- Greedy first, then two samples, for different readings of the same spot.
M.SAMPLES = { { 0.0, 0 }, { 0.7, 1 }, { 0.7, 2 } }
M.CONTEXT_BEFORE = 3000
M.CONTEXT_AFTER = 1500

--- Inside async.run: the real members of the std type at [target] that a small model's guesses for this
--- spot point to; [caret] is the cursor's byte offset in [source] (0-based: the text before it is
--- source:sub(1, caret)). [stale]() true stops early with nothing. Never raises: no answer, no options.
function M.members(target, source, caret, std, model, stale)
  local current, deprecated = std:current_members(target.path)
  if not current then return {} end
  local prefix = source:sub(math.max(1, caret - M.CONTEXT_BEFORE + 1), caret)
  local suffix = source:sub(caret + 1, caret + M.CONTEXT_AFTER)
  local function guess(sample)
    local ok, text = pcall(model.fill, model, prefix, suffix, sample[1], sample[2])
    if ok then return target.typed .. text end
    return nil
  end
  -- If the model isn't loaded (it was unloaded after a while, or Ollama just started), the first guess
  -- runs out of time: load it, which takes a few seconds once, and ask again.
  local guesses = {}
  local first = guess(M.SAMPLES[1])
  if not first then
    if stale() or not pcall(model.load, model) then return {} end
    first = guess(M.SAMPLES[1])
  end
  guesses[#guesses + 1] = first
  for k = 2, #M.SAMPLES do
    if stale() then return {} end
    guesses[#guesses + 1] = guess(M.SAMPLES[k])
  end
  if stale() then return {} end
  return M.rank(util.filter(guesses, function(g) return g ~= nil end), current, deprecated, target.typed)
end

--- How a hint is put to the learner, in the original's words (without its key).
function M.rename_message(hint)
  return "Did you mean " .. hint.new .. "?" .. (hint.note and (" (" .. hint.note .. ")") or "")
end

function M.members_message(target, options)
  local names = util.map(options, function(o) return o.name .. (o.was and (" (not " .. o.was .. ")") or "") end)
  return "Did you mean " .. target.owner .. "." .. table.concat(names, ", ") .. "?"
end

return M
