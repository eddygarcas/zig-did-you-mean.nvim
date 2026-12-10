-- Asks the model to look over a function that compiles, for lines written an outdated or roundabout way
-- that no rule in idioms.lua or std's deprecation notes catches (a port of Reviewer.kt). Every rewrite it
-- proposes must keep the file compiling, on a line zig really checks, and use only names and values the
-- line already had; the rest is dropped. Accepted rewrites are saved, so the same line elsewhere is
-- rewritten without the model (learned).
local util = require("zig-did-you-mean.util")
local regex = require("zig-did-you-mean.regex")
local zigc = require("zig-did-you-mean.zig")
local fixes = require("zig-did-you-mean.fixes")
local migrations = require("zig-did-you-mean.migrations")

local M = {}

local MAX_CHANGES = 3
--- A second round gives the model the compiler's reasons, as for errors.
local ROUNDS = 2
local MAX_TOKENS = 600
local CODE_SPAN = regex.new("`[^`\n]+`")
local WHOLE_MEMCPY = regex.new([[@memcpy\(\s*&?([\w.]+)\s*,\s*&?([\w.]+)\s*\)]])
local CRASHES = { "unreachable", "undefined", "@panic", "@trap" }
local LOOP = regex.new([[\bfor\s*\(([^)]*)\)]])

--- The note under a rewrite from the model's review: the compiler shows a rewrite compiles, not that it
--- does the same, unlike for the rules' rewrites.
M.NOTE = "From the model's review: it compiles, but check that it does the same."

M.SYSTEM = "Find lines that do by hand, or in an outdated way, what this Zig version has a shorter current form for. "
  .. "Current forms include: the builtins @max, @min, @abs, @memcpy, @memset and @splat; `orelse` for "
  .. "optionals and `catch` for error unions; decl literals such as .empty and .init; result types instead "
  .. "of @as; std functions that replaced older ones. Each change replaces ONE line with ONE shorter or "
  .. "simpler line that does exactly the same: same names, same values, same result type, same behaviour. "
  .. "Never change only spacing, names or comments, never only make something explicit, never add error "
  .. "handling. If no line needs changing, return an empty list. In 'original' copy the line as it is, "
  .. "without its number; in 'reason' say in one short sentence why the new way is better. "
  .. "The rules below override what you remember.\n"

M.SCHEMA = {
  type = "object",
  properties = {
    changes = {
      type = "array",
      items = {
        type = "object",
        properties = {
          line = { type = "integer" },
          original = { type = "string" },
          replacement = { type = "string" },
          reason = { type = "string" },
        },
        required = { "line", "original", "replacement", "reason" },
      },
    },
  },
  required = { "changes" },
}

local function tokens(text)
  return util.filter(fixes.tokens(text), function(t) return not util.is_blank(t) end)
end

local function contains(list, v)
  for _, x in ipairs(list) do
    if x == v then return true end
  end
  return false
end

local function count(list, v)
  local n = 0
  for _, x in ipairs(list) do
    if x == v then n = n + 1 end
  end
  return n
end

--- Why [replacement] may not do the same as [original], which the compiler can't tell; nil if no reason
--- is known. It must change the code, and use no value (number, string, character) and no local name
--- the line didn't have, apart from new loop captures (`std`, types and members are fine). Known traps
--- that compile are caught too.
function M.doubt(original, replacement)
  local before = util.split_comment(original)
  local after = util.split_comment(replacement)
  if util.is_blank(after) or before:gsub("%s", "") == after:gsub("%s", "") then return "it doesn't change the code." end
  local old = {}
  for _, t in ipairs(fixes.tokens(before)) do
    old[t] = true
  end
  local captures = {}
  for inside in after:gmatch("|([^|]*)|") do
    for _, t in ipairs(fixes.tokens(inside)) do
      captures[t] = true
    end
  end
  local previous, before_previous = "", ""
  local new_tokens = tokens(after)
  for _, token in ipairs(new_tokens) do
    local member = previous == "." and before_previous ~= "." -- not the end of a range, `0..n`
    before_previous = previous
    previous = token
    local first = token:sub(1, 1)
    local literal = first == '"' or first == "'" or first:match("%d") ~= nil
    if literal and not old[token] then return "it uses the value " .. token .. ", which the line doesn't have." end
    if fixes.is_name(token) and not member and not fixes.is_known(token) and not old[token] and not captures[token] then
      return "it uses the name " .. token .. ", which the line doesn't have."
    end
  end
  local old_tokens = tokens(before)
  local a, b = vim.list_slice(old_tokens, 1, #old_tokens), vim.list_slice(new_tokens, 1, #new_tokens)
  table.sort(a)
  table.sort(b)
  if vim.deep_equal(a, b) then return "it only reorders the line." end
  -- Errors must still be returned, not turned into crashes or ignored.
  if count(new_tokens, "try") < count(old_tokens, "try") then return "it no longer returns the error with try." end
  for _, crash in ipairs(CRASHES) do
    if contains(new_tokens, crash) and not contains(old_tokens, crash) then
      return "it adds " .. crash .. ", which the line didn't have."
    end
  end
  -- @memcpy panics unless both have the same length; only a loop over both together ensured that.
  local _, _, copy = WHOLE_MEMCPY:find(after)
  if copy and not before:find("@memcpy", 1, true) then
    local _, _, loop = LOOP:find(before)
    local looped = {}
    if loop then
      for _, part in ipairs(vim.split(loop[1], ",", { plain = true })) do
        looped[(util.trim(part):gsub("^&", ""))] = true
      end
    end
    if not looped[copy[1]] or not looped[copy[2]] then
      return "@memcpy needs both of the same length, which the line doesn't ensure; copy into a slice "
        .. "of the right length, such as dst[0..src.len]."
    end
  end
  return nil
end

function M.plausible(original, replacement)
  return M.doubt(original, replacement) == nil
end

--- The model's line number if [original] is on it, else the one line of [fn] ({ start, stop }) that
--- reads [original]; nil if there is none (or several).
function M.locate(lines, fn, number, original)
  local function normal(text)
    return (util.split_comment(text):gsub("%s+", ""))
  end
  local wanted = normal((original:gsub("^%s*%d+:%s?", "")))
  if wanted == "" then return nil end
  if number >= fn.start and number <= fn.stop and normal(lines[number]) == wanted then return number end
  local found
  for i = fn.start, fn.stop do
    if normal(lines[i]) == wanted then
      if found then return nil end
      found = i
    end
  end
  return found
end

--- Rewrites the model taught for lines like these before, to be checked like those from idioms.lua:
--- { line, original, candidates, reason, key, note }.
function M.learned(lines, store)
  local out = {}
  if not store then return out end
  for index, line in ipairs(lines) do
    local code, comment = util.split_comment(line)
    if not util.is_blank(code) then
      local pattern = fixes.pattern(fixes.REVIEW, line)
      local saved = store:find(pattern.key)
      local rewrite = saved and pattern:render(saved.template)
      if rewrite then
        local gap = code:sub(#util.trim_end(code) + 1)
        out[#out + 1] = {
          line = index,
          original = line,
          candidates = { util.indent_of(code) .. rewrite .. (comment and (gap .. comment) or "") },
          reason = pattern:render(saved.reason) or "",
          key = fixes.REVIEW,
          note = M.NOTE,
        }
      end
    end
  end
  return out
end

local Reviewer = {}
Reviewer.__index = Reviewer

--- [ctx]: { zig, ollama, store (may be nil), rules (text), stale (true once the answer would be stale),
--- on_answer (the model's raw answers) }.
function M.new(ctx)
  return setmetatable({
    zig = ctx.zig, ollama = ctx.ollama, store = ctx.store, rules = ctx.rules or "",
    stale = ctx.stale or function() return false end, on_answer = ctx.on_answer or function() end,
  }, Reviewer)
end

local function text(v)
  if type(v) == "string" then return v end
  return ""
end

--- Inside async.run: checked rewrites inside [fn] ({ start, stop }) of [source], which compiles
--- ([check]), as suggestions; lines in [skip] (a set) are left alone. Stops with what it has once stale.
function Reviewer:review(source, check, fn, skip)
  skip = skip or {}
  local lines = util.lines(source)
  local numbered = {}
  for i = fn.start, fn.stop do
    numbered[#numbered + 1] = i .. ": " .. lines[i]
  end
  local messages = {
    { role = "system", content = "You review Zig " .. self.zig:version() .. " code that compiles. " .. M.SYSTEM .. self.rules },
    { role = "user", content = "Function (line numbers on the left):\n" .. table.concat(numbered, "\n") },
  }
  local accepted = {}
  local function taken(line)
    return util.any(accepted, function(s) return s.line == line end)
  end
  for _ = 1, ROUNDS do
    if self.stale() then return accepted end
    local raw = self.ollama:chat(messages, M.SCHEMA, 0.0, MAX_TOKENS)
    self.on_answer(raw)
    local ok, decoded = pcall(vim.json.decode, raw, { luanil = { object = true, array = true } })
    local changes = ok and type(decoded) == "table" and decoded.changes
    if type(changes) ~= "table" then return accepted end -- a truncated answer
    local failed, failed_order = {}, {} -- why the compiler (or a check) rejected a change, by line
    local function fail(line, why)
      if not failed[line] then
        failed[line] = why
        failed_order[#failed_order + 1] = line
      end
    end
    local n = 0
    for _, change in ipairs(changes) do
      if type(change) == "table" then
        n = n + 1
        if n > MAX_CHANGES then break end
        if self.stale() then return accepted end
        local number = type(change.line) == "number" and math.floor(change.line) or 0
        local line = M.locate(lines, fn, number, text(change.original))
        if line and not skip[line] and not taken(line) then
          local original = lines[line]
          local code = util.trim(util.lines(text(change.replacement))[1] or "")
          code = util.trim((code:gsub("^" .. line .. ":", "")))
          local reason = util.trim(text(change.reason))
          if code ~= "" and reason ~= "" then
            local suggester = require("zig-did-you-mean.suggester")
            local replacement = util.indent_of(original) .. suggester.restore_ending(code, original)
            local why = M.doubt(original, replacement)
            local pattern = fixes.pattern(fixes.REVIEW, original)
            if why then
              fail(line, "Line " .. line .. ", `" .. util.trim(replacement) .. "`: " .. why)
            elseif not (self.store and self.store:is_rejected(pattern.key, pattern:template(replacement)))
              -- Only a line zig analyses can show that a rewrite compiles.
              and self.zig:analyses(source, line) then
              local new = vim.list_slice(lines, 1, #lines)
              new[line] = replacement
              local after = self.zig:check(table.concat(new, "\n"))
              if not zigc.keeps_working(check, after) then
                local old = {}
                for _, e in ipairs(check.errors) do
                  old[e.line .. "\0" .. e.message] = true
                end
                local errors = {}
                for _, e in ipairs(after.errors) do
                  if not old[e.line .. "\0" .. e.message] and #errors < 2 then errors[#errors + 1] = e.message end
                end
                fail(line, "Line " .. line .. ", `" .. util.trim(replacement) .. "`: "
                  .. (#errors > 0 and table.concat(errors, "; ") or "it no longer compiles"))
              else
                if self.store then
                  self.store:save(pattern.key, {
                    template = pattern:template(replacement),
                    reason = migrations.re_gsub(CODE_SPAN, reason, function(_, whole) return pattern:template(whole) end),
                  })
                end
                accepted[#accepted + 1] = { line = line, original = original, replacement = replacement, reason = reason,
                  error = fixes.REVIEW, offset = 0 }
              end
            end
          end
        end
      end
    end
    local left = util.filter(failed_order, function(l) return not taken(l) end) -- another change for that line worked
    if #left == 0 then return accepted end
    messages[#messages + 1] = { role = "assistant", content = raw }
    messages[#messages + 1] = { role = "user", content = "The compiler rejected these changes:\n"
      .. table.concat(util.map(left, function(l) return failed[l] end), "\n")
      .. "\nGive a corrected change for those lines only if there is one that does exactly the same; otherwise an "
      .. "empty list. In 'reason', compare with the original line, not with the rejected change." }
  end
  return accepted
end

return M
