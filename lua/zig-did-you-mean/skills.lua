-- Short guides for the model about one kind of mistake (a port of Skills.kt), added to a fix prompt only
-- when their `when:` pattern matches the error or the code: the model's context is small, so guides
-- that don't apply are left out. A skill is a Markdown file:
--   ---
--   when: has no member named 'min'|std\.math\.min
--   ---
--   std.math.min was replaced by the builtin @min(a, b). ...
local util = require("zig-did-you-mean.util")
local regex = require("zig-did-you-mean.regex")

local M = {}

--- Where a project keeps its own skills, which come before the plugin's.
M.PROJECT_FOLDER = ".zig-did-you-mean/skills"
local MAX_SKILLS = 3
local MAX_CHARS = 1600

--- A skill { name, trigger, body }, or nil if [text] has no `when:` line or its pattern isn't valid.
function M.parse(name, text)
  text = text:gsub("\r\n", "\n")
  local header, rest = text:match("^%-%-%-\n(.-)\n%-%-%-\n()")
  if not header then return nil end
  local pattern
  for _, l in ipairs(util.lines(header)) do
    local p = util.trim(l):match("^when:(.*)$")
    if p then
      pattern = util.trim(p)
      break
    end
  end
  if not pattern then return nil end
  local ok, trigger = pcall(regex.new, pattern)
  if not ok then return nil end
  local body = util.trim(text:sub(rest))
  if body == "" then return nil end
  return { name = name, trigger = trigger, body = body }
end

local built_in
--- The skills that come with the plugin, listed in data/skills/index.txt.
function M.built_in()
  if not built_in then
    built_in = {}
    local dir = util.root() .. "/data/skills"
    for _, l in ipairs(util.lines(util.read_file(dir .. "/index.txt") or "")) do
      local name = util.trim(l)
      if name ~= "" and name:sub(1, 1) ~= "#" then
        local text = util.read_file(dir .. "/" .. name .. ".md")
        local skill = text and M.parse(name, text)
        if skill then built_in[#built_in + 1] = skill end
      end
    end
  end
  return built_in
end

--- Skills the user wrote: every `.md` file in [dir]. Read each time, so edits apply at once.
function M.from_folder(dir)
  if not dir or vim.fn.isdirectory(dir) == 0 then return {} end
  local names = {}
  for name, kind in vim.fs.dir(dir) do
    if kind == "file" and name:match("%.md$") then names[#names + 1] = name end
  end
  table.sort(names)
  local out = {}
  for _, name in ipairs(names) do
    local text = util.read_file(dir .. "/" .. name)
    local skill = text and M.parse((name:gsub("%.md$", "")), text)
    if skill then out[#out + 1] = skill end
  end
  return out
end

--- The skills for a problem described by [text] (the error, its notes and the code), the user's first:
--- those that match most often lead, within a size the model's context can take.
function M.select(skills, text)
  local hits = {}
  for i, s in ipairs(skills) do
    local n = #s.trigger:find_all(text)
    if n > 0 then hits[#hits + 1] = { skill = s, n = n, i = i } end
  end
  table.sort(hits, function(a, b)
    if a.n ~= b.n then return a.n > b.n end
    return a.i < b.i -- a stable sort, as Kotlin's
  end)
  local chosen, size = {}, 0
  for _, hit in ipairs(hits) do
    if #chosen < MAX_SKILLS and size + #hit.skill.body <= MAX_CHARS then
      chosen[#chosen + 1] = hit.skill
      size = size + #hit.skill.body
    end
  end
  return chosen
end

--- The prompt text for [skills], or "" for none.
function M.prompt(skills)
  if #skills == 0 then return "" end
  return "\n\nNotes for this kind of mistake:\n" .. table.concat(util.map(skills, function(s) return s.body end), "\n\n")
end

return M
