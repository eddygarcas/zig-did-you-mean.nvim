-- Code that works but has a current way of writing it (a port of DidYouMeanService.idioms and verify):
-- lines the rules of idioms.lua rewrite, each rewrite checked by zig in the background and shown once it
-- keeps the file working. Only for code that compiles; only lines zig really analyses (a rewrite in code
-- nothing uses would "compile" without being checked at all).
local util = require("zig-did-you-mean.util")
local async = require("zig-did-you-mean.async")
local config = require("zig-did-you-mean.config")
local zigc = require("zig-did-you-mean.zig")
local fixes = require("zig-did-you-mean.fixes")
local idioms = require("zig-did-you-mean.idioms")

local M = {}

local MAX_IDIOMS = 10
local MAX_REWRITES = 500

--- Checked rewrites, by the code around the line: a suggestion, or false when none of the candidates
--- kept the file working. The newest MAX_REWRITES.
local rewrites, order = {}, {}
--- Per document while rewrites are checked: { again = true } if it was checked again meanwhile.
local jobs = {}

local function remember(key, value)
  if rewrites[key] == nil then order[#order + 1] = key end
  rewrites[key] = value
  while #order > MAX_REWRITES do
    rewrites[table.remove(order, 1)] = nil
  end
end

local function key(lines, m)
  return "idiom\n" .. util.excerpt(lines, m.line)
end

function M.reset()
  rewrites, order, jobs = {}, {}, {}
end

--- Whether rewrites are being checked for [uri] (for tests).
function M.busy(uri)
  return jobs[uri] ~= nil
end

--- "Don't suggest this again" for [s]: forgotten here (the saved rejection keeps it from coming back).
function M.reject(s)
  for k, v in pairs(rewrites) do
    if v and v.original == s.original and v.replacement == s.replacement then rewrites[k] = false end
  end
end

--- The lines of [lines] the rules rewrite (extra: more matches), one per line, leaving out the lines in
--- [taken].
function M.matches(lines, taken, extra)
  local all = config.options.suggest_current_way and idioms.find(lines) or {}
  vim.list_extend(all, extra or {})
  local out, seen = {}, {}
  for _, m in ipairs(all) do
    if not seen[m.line] and not taken[m.line] and #out < MAX_IDIOMS then
      seen[m.line] = true
      out[#out + 1] = m
    end
  end
  return out
end

--- Inside async.run: the first of [m]'s candidates that keeps [text] (whose check is [check]) working,
--- if zig analyses the line; nil if none. [stale]() true stops it (raises "stale").
local function verify(zig, text, check, m, store, stale)
  local lines = util.lines(text)
  -- Only a line zig actually checks can show that a rewrite compiles.
  if not zig:analyses(text, m.line) then return nil end
  local pattern = fixes.pattern(m.key, m.original)
  for _, candidate in ipairs(m.candidates) do
    if stale() then error("stale", 0) end
    if not (store and store:is_rejected(pattern.key, pattern:template(candidate))) then
      local new = vim.list_slice(lines, 1, #lines)
      new[m.line] = candidate
      if zigc.keeps_working(check, zig:check(table.concat(new, "\n"))) then return candidate end
    end
  end
  return nil
end
M.verify = verify

--- The weak findings known now for the document [uri], whose last check [ctx] holds: { text, check,
--- zig, taken (lines already marked), store, matches (extra matches), is_current(), found() }.
--- Missing rewrites are checked in the background, one document at a time; ctx.found() is called
--- when one is accepted, and once more when the document was checked again meanwhile.
function M.findings(uri, ctx)
  local check = ctx.check
  if not check or check.stage < zigc.Stage.OUTDATED or not ctx.zig or not config.options.suggest_current_way then return {} end
  local lines = util.lines(ctx.text)
  local matches = M.matches(lines, ctx.taken or {}, ctx.matches)
  local known, missing = {}, {}
  for _, m in ipairs(matches) do
    local value = rewrites[key(lines, m)]
    if value == nil then missing[#missing + 1] = m elseif value then known[#known + 1] = { m, value } end
  end
  if #missing > 0 then
    if jobs[uri] then
      jobs[uri].again = true
    else
      jobs[uri] = {}
      local text, zig, store = ctx.text, ctx.zig, ctx.store
      async.run(function()
        for _, m in ipairs(missing) do
          if not ctx.is_current() then return end
          local ok, accepted = pcall(verify, zig, text, check, m, store, function() return not ctx.is_current() end)
          if not ok then
            if accepted == "stale" then return end
            error(accepted, 0)
          end
          remember(key(lines, m), accepted and {
            line = m.line, original = m.original, replacement = accepted, reason = m.reason, error = m.key, offset = 0,
          } or false)
          if accepted then ctx.found() end
        end
      end, function(err)
        local again = jobs[uri] and jobs[uri].again
        jobs[uri] = nil
        if err then M.last_error = err end
        if again then ctx.found() end
      end)
    end
  end
  local out = {}
  for _, pair in ipairs(known) do
    local m, s = pair[1], vim.deepcopy(pair[2])
    s.line = m.line
    out[#out + 1] = { line = m.line, line_text = m.original, weak = true, working = true, fix = s, note = m.note }
  end
  return out
end

return M
