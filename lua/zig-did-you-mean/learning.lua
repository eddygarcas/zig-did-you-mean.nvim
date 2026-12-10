-- How much help each idea still gets, and the steps on a mistake (a port of Learning.kt).
-- The help fades as the learner fixes an idea's mistakes on their own: the hints and the idea, then the
-- fix (or an example); after once, an example instead of the fix; after twice, only the mark, and
-- "I'm stuck" brings the hints back.
local util = require("zig-did-you-mean.util")

local M = {}

M.Help = { FULL = "full", NO_FIX = "no_fix", MARK_ONLY = "mark_only" }

function M.help_after(fixed_alone)
  if fixed_alone <= 0 then return M.Help.FULL end
  if fixed_alone == 1 then return M.Help.NO_FIX end
  return M.Help.MARK_ONLY
end

---------------------------------------------------------------------------------------------------
-- Progress: how often the learner fixed each idea's mistake on their own, kept between sessions.

local Progress = {}
Progress.__index = Progress

--- A progress kept in [path] (a JSON file), or only in memory when path is nil.
function M.new_progress(path)
  local self = setmetatable({ path = path, fixed_alone = {} }, Progress)
  if path then
    local stored = util.read_json(path)
    if type(stored) == "table" and type(stored.fixedAlone) == "table" then
      for k, v in pairs(stored.fixedAlone) do
        if type(v) == "number" then self.fixed_alone[k] = v end
      end
    end
  end
  return self
end

function Progress:save()
  if not self.path then return end
  local values = vim.empty_dict()
  for k, v in pairs(self.fixed_alone) do
    values[k] = v
  end
  pcall(util.write_json, self.path, { fixedAlone = values })
end

function Progress:fixed(concept)
  return self.fixed_alone[concept] or 0
end

function Progress:help(concept)
  return M.help_after(self:fixed(concept))
end

--- How many ideas the learner has fixed on their own at least once.
function Progress:learned()
  local n = 0
  for _, v in pairs(self.fixed_alone) do
    if v > 0 then n = n + 1 end
  end
  return n
end

function Progress:solved_alone(concept, times)
  self.fixed_alone[concept] = self:fixed(concept) + (times or 1)
  self:save()
end

--- Stuck: the idea gets one level more help again.
function Progress:stuck(concept)
  self.fixed_alone[concept] = math.max(math.min(self:fixed(concept), 2) - 1, 0)
  self:save()
end

function Progress:reset()
  self.fixed_alone = {}
  self:save()
end

local progress
--- The progress shared by all buffers: in Neovim's data folder unless setup gave another path.
function M.progress()
  if not progress then
    local path = require("zig-did-you-mean.config").options.progress_file
    if path == nil then path = vim.fn.stdpath("data") .. "/zig-did-you-mean/learning.json" end
    progress = M.new_progress(path ~= false and path or nil)
  end
  return progress
end

function M.set_progress(p)
  progress = p
end

---------------------------------------------------------------------------------------------------
-- How far the learner has gone with each mistake: 0 nothing yet, 1 had the hint, 2 had the idea.
-- A mistake is an idea on a line's text, so editing the line starts over.

local levels = {}
--- Mistakes of each idea the plugin's fix just removed: those weren't fixed by the learner.
local fixed_by_plugin = {}

function M.key(concept_id, line_text)
  return concept_id .. "\n" .. util.trim(line_text)
end

function M.level(key)
  return levels[key] or 0
end

function M.advance(key)
  levels[key] = math.min(M.level(key) + 1, 2)
end

function M.set_level(key, level)
  levels[key] = level
end

function M.applied_fix(concept)
  fixed_by_plugin[concept] = (fixed_by_plugin[concept] or 0) + 1
end

function M.forget()
  levels = {}
  fixed_by_plugin = {}
end

--- Counts the mistakes the learner fixed on their own, from the ideas' mistakes in a file [before] and
--- [after] an edit (counts by idea id), each with how far zig got. Fewer mistakes of an idea at a later
--- or the same stage were fixed; at an earlier stage, a new syntax error may only hide them.
function M.record_fixed(before, before_stage, after, after_stage, prog)
  if after_stage < before_stage then return end
  for concept, count in pairs(before) do
    local gone = count - (after[concept] or 0)
    if gone > 0 then
      -- The next mistake of this idea starts from the first step again, with the help it has then.
      for key in pairs(levels) do
        if util.starts_with(key, concept .. "\n") then levels[key] = nil end
      end
      local by_plugin = math.min(gone, fixed_by_plugin[concept] or 0)
      if by_plugin > 0 then fixed_by_plugin[concept] = fixed_by_plugin[concept] - by_plugin end
      if gone - by_plugin > 0 then prog:solved_alone(concept, gone - by_plugin) end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- What each step shows, as Markdown (the catalogue's `code` is already Markdown code).

M.AGAIN = "Code action again"

function M.hint(concept)
  return "**Hint**\n\n" .. concept.hint .. "\n\n*" .. M.AGAIN .. ": the idea behind it*"
end

function M.explanation(concept, docs, has_fix, picked_by_model)
  local parts = { "**" .. concept.title .. "**", concept.explain, "*" .. concept.ruby .. "*" }
  if docs and concept.docs then
    parts[#parts + 1] = "[Zig language reference: " .. concept.docs:gsub("%-", " ") .. "](" .. docs .. "#" .. concept.docs .. ")"
  end
  if picked_by_model then
    parts[#parts + 1] = "*The model chose this idea for this mistake, so it may not fit exactly.*"
  end
  parts[#parts + 1] = "*" .. M.AGAIN .. ": " .. (has_fix and "the fix" or "an example") .. "*"
  return table.concat(parts, "\n\n")
end

function M.example(concept)
  return "**Example**\n\n```zig\n" .. concept.example .. "\n```"
end

--- Under a mistake: less help as the learner fixes this idea's mistakes on their own.
function M.note(concept_id, prog)
  local times = (prog or M.progress()):fixed(concept_id)
  local help = M.help_after(times)
  if help == M.Help.FULL then return "Code action: a hint" end
  if help == M.Help.NO_FIX then return "You fixed this once before. Code action: a hint" end
  return "You fixed this " .. times .. " times before: you know this one."
end

---------------------------------------------------------------------------------------------------
-- One step on a mistake, a little more each time: a question, then the idea, then the fix (or an
-- example). [finding] is { concept, line_text, docs, picked_by_model, fix } where fix, if any, is a
-- suggestion of suggester.lua ({ line, original, replacement, ... }), found in the background.

function M.step_title(finding, prog)
  prog = prog or M.progress()
  local key = M.key(finding.concept.id, finding.line_text)
  local help = prog:help(finding.concept.id)
  local level = M.level(key)
  local fix = help == M.Help.FULL and finding.fix or nil
  if help == M.Help.MARK_ONLY then return "I'm stuck: give me a hint" end
  if level == 0 then return "Give me a hint" end
  if level == 1 then return "Explain the idea behind this" end
  if fix then return require("zig-did-you-mean.suggester").title(fix) end
  return "Show an example"
end

--- Takes the step: returns { markdown = text } to show, or { fix = fix } to apply.
function M.take_step(finding, prog)
  prog = prog or M.progress()
  local concept = finding.concept
  local key = M.key(concept.id, finding.line_text)
  local help = prog:help(concept.id)
  if help == M.Help.MARK_ONLY then
    -- The hints come back, for this idea from now on too, until it is fixed alone again.
    prog:stuck(concept.id)
    M.set_level(key, 1)
    return { markdown = M.hint(concept) }
  end
  local step = M.level(key)
  local fix = help == M.Help.FULL and finding.fix or nil
  M.advance(key)
  if step == 0 then return { markdown = M.hint(concept) } end
  if step == 1 then
    return { markdown = M.explanation(concept, finding.docs, fix ~= nil, finding.picked_by_model) }
  end
  if fix then
    M.applied_fix(concept.id)
    return { fix = fix }
  end
  return { markdown = M.example(concept) }
end

return M
