-- Code that works but has a current way of writing it (a port of DidYouMeanService.idioms, verify and
-- reviews): lines the rules of idioms.lua rewrite, each rewrite checked by zig in the background and
-- shown once it keeps the file working; and functions edited since the file was opened, looked over by
-- the model (reviewer.lua) once the file compiles. Only for code that compiles; only lines zig really
-- analyses (a rewrite in code nothing uses would "compile" without being checked at all).
local util = require("zig-did-you-mean.util")
local async = require("zig-did-you-mean.async")
local config = require("zig-did-you-mean.config")
local zigc = require("zig-did-you-mean.zig")
local fixes = require("zig-did-you-mean.fixes")
local idioms = require("zig-did-you-mean.idioms")
local reviewer = require("zig-did-you-mean.reviewer")
local functions = require("zig-did-you-mean.functions")
local ollama = require("zig-did-you-mean.ollama")

local M = {}

local MAX_IDIOMS = 10
local MAX_REWRITES = 500
local MAX_REVIEWS = 2
local MAX_STORED_REVIEWS = 200
--- Longer functions don't fit in the model's context with the rules.
local MAX_FUNCTION_LINES = 120
--- Longer than for errors: a review is only worth it once the learner has stopped typing (ms).
M.REVIEW_PAUSE = 2000

--- Checked rewrites, by the code around the line: a suggestion, or false when none of the candidates
--- kept the file working. The newest MAX_REWRITES.
local rewrites, order = {}, {}
--- Per document while rewrites are checked: { again = true } if it was checked again meanwhile.
local jobs = {}
--- Checked rewrites from the model's review, by function text; lines count from the function's first.
local reviews, review_order = {}, {}
local review_jobs = {}
--- The functions of each document as first seen: those are not "edited", and aren't reviewed.
local baselines = {}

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
  reviews, review_order, review_jobs, baselines = {}, {}, {}, {}
end

--- The document [uri] was closed.
function M.forget(uri)
  baselines[uri] = nil
end

--- Whether rewrites are being checked or functions reviewed for [uri] (for tests).
function M.busy(uri)
  return jobs[uri] ~= nil or review_jobs[uri] ~= nil
end

--- "Don't suggest this again" for [s]: forgotten here (the saved rejection keeps it from coming back).
function M.reject(s)
  for k, v in pairs(rewrites) do
    if v and v.original == s.original and v.replacement == s.replacement then rewrites[k] = false end
  end
  for _, found in pairs(reviews) do
    for i = #found, 1, -1 do
      if found[i].original == s.original and found[i].replacement == s.replacement then table.remove(found, i) end
    end
  end
end

--- The lines of [lines] the rules rewrite (extra: more matches, such as what reviews taught), one per
--- line, leaving out the lines in [taken].
function M.matches(lines, taken, extra, store)
  local all = config.options.suggest_current_way and idioms.find(lines) or {}
  -- What the model's reviews taught before, wherever the same line turns up.
  if config.options.review_edited then vim.list_extend(all, reviewer.learned(lines, store)) end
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
  local lines = util.lines(ctx.text)
  -- The functions as first seen, whatever the check: only those changed since are reviewed.
  if not baselines[uri] then
    baselines[uri] = {}
    for _, f in ipairs(functions.find(lines)) do
      baselines[uri][f.text] = true
    end
  end
  if not check or check.stage < zigc.Stage.OUTDATED or not ctx.zig then return {} end
  if not (config.options.suggest_current_way or config.options.review_edited) then return {} end
  local matches = M.matches(lines, ctx.taken or {}, ctx.matches, ctx.store)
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
  local out, taken = {}, vim.deepcopy(ctx.taken or {})
  for _, pair in ipairs(known) do
    local m, s = pair[1], vim.deepcopy(pair[2])
    s.line = m.line
    taken[m.line] = true
    out[#out + 1] = { line = m.line, line_text = m.original, weak = true, working = true, fix = s, note = m.note }
  end
  -- One mark per line: a compile error first, then a rule, then the review.
  for _, f in ipairs(M.reviewed(uri, ctx, lines, taken)) do
    if not taken[f.line] then
      taken[f.line] = true
      out[#out + 1] = f
    end
  end
  return out
end

local function remember_review(text, found)
  if reviews[text] == nil then review_order[#review_order + 1] = text end
  reviews[text] = found
  while #review_order > MAX_STORED_REVIEWS do
    reviews[table.remove(review_order, 1)] = nil
  end
end

--- Functions edited since the document was opened are looked over by the model once it compiles, for
--- outdated code no rule catches (reviewer.lua): the findings known now, and missing reviews started in
--- the background after a pause (M.REVIEW_PAUSE), at most two functions at a time.
function M.reviewed(uri, ctx, lines, taken)
  if not config.options.review_edited then return {} end
  local baseline = baselines[uri] or {}
  local known, missing = {}, {}
  for _, f in ipairs(functions.find(lines)) do
    if not baseline[f.text] and f.stop - f.start < MAX_FUNCTION_LINES then
      if reviews[f.text] then known[#known + 1] = f else missing[#missing + 1] = f end
    end
  end
  if #missing > 0 then
    if review_jobs[uri] then
      review_jobs[uri].again = true
    else
      review_jobs[uri] = {}
      local text, check, zig, store = ctx.text, ctx.check, ctx.zig, ctx.store
      local stale = function() return not ctx.is_current() end
      async.run(function()
        async.await(function(cb) vim.defer_fn(cb, M.REVIEW_PAUSE) end)
        local r = reviewer.new({ zig = zig, ollama = ollama.from_config("review"), store = store,
          rules = require("zig-did-you-mean.suggester").rules(), stale = stale })
        for n = 1, math.min(MAX_REVIEWS, #missing) do
          if stale() then return end
          local f = missing[n]
          local found = r:review(text, check, f, taken)
          if stale() then return end
          remember_review(f.text, util.map(found, function(s)
            local copy = vim.deepcopy(s)
            copy.line = s.line - f.start
            return copy
          end))
          if #found > 0 then ctx.found() end
        end
      end, function(err)
        local again = review_jobs[uri] and review_jobs[uri].again
        review_jobs[uri] = nil
        if err then
          M.last_error = err
          if not M.warned then
            M.warned = true
            require("zig-did-you-mean.ui").notify("Couldn't ask the model for a review: " .. tostring(err):match("^[^\n]*"),
              vim.log.levels.WARN)
          end
        else
          M.warned = false
        end
        if again then ctx.found() end
      end)
    end
  end
  local out = {}
  for _, f in ipairs(known) do
    for _, found in ipairs(reviews[f.text]) do
      local s = vim.deepcopy(found)
      s.line = f.start + found.line
      if lines[s.line] == s.original then
        out[#out + 1] = { line = s.line, line_text = s.original, weak = true, working = true, fix = s, note = reviewer.NOTE }
      end
    end
  end
  return out
end

return M
