-- Line-by-line help from a `// goal:` comment (a port of Goals.kt): the learner writes what they want to
-- do, and asks for the next step each time, never the whole code. The model writes a solution once,
-- hidden; it is compiled with the learner's file and the learner's tests are run, and the model fixes
-- what doesn't compile or pass. Each step is then the next line of that solution the learner hasn't
-- written. If the learner writes something else, the solution is written again from their code.
local util = require("zig-did-you-mean.util")
local regex = require("zig-did-you-mean.regex")
local async = require("zig-did-you-mean.async")
local concepts = require("zig-did-you-mean.concepts")
local learning = require("zig-did-you-mean.learning")
local migrations = require("zig-did-you-mean.migrations")

local M = {}

local STD_NAME = regex.new([[\bstd(?:\.[A-Za-z_][A-Za-z0-9_]*)+]])
local FUNCTION = regex.new([[^\s*(?:pub\s+)?fn\s]])
local FUNCTION_NAME = regex.new([[\bfn\s+([A-Za-z_][A-Za-z0-9_]*)]])
local TEST = regex.new([[^\s*test\s+"((?:\\.|[^"\\])*)"\s*\{]])
local PARAM_STD_TYPE = regex.new([[:\s*(?:\*|\?|const\s+)*std\.([\w.]+)]])
local ATTEMPTS = 6
local MAX_ERRORS = 3
local MIGRATION_TRIES = 3
local STORED_PLANS = 300
local STD_OWNERS = { "mem", "ascii", "fmt", "mem.Allocator" }

--- The latest solution for each goal, by plan key; plan = { lines = { { code, explain } } }.
local plans = {}
local plan_order = {}
--- The learner's code each plan was made for, by plan key.
local made_for = {}
--- Plans being worked out, by plan key: { waiters }. Asking again waits for the one under way.
local pending = {}
--- Where plans are kept between sessions, one file per zig version and model; nil keeps them in memory.
local store_file

--- For tests and the live check: each attempt at a plan, with its errors.
M.log = nil

local function goal_match(line)
  local text = line:match("^%s*//%s*goal:%s*(.-)%s*$")
  if text and text ~= "" then return text end
  return nil
end

local function first_non_space(line)
  local i = line:find("%S")
  return i and (i - 1) or -1
end

--- The goals in [lines]: { line, text, last_line, code, function_text, name } (lines are 1-based). A goal's
--- code is the lines after it, up to the next goal or the end of its block.
function M.find(lines)
  local out = {}
  for i, l in ipairs(lines) do
    local text = goal_match(l)
    if text then
      local indent = first_non_space(l)
      local last = i
      for j = i + 1, #lines do
        local line = lines[j]
        if goal_match(line) then break end
        if not util.is_blank(line) and first_non_space(line) < indent then break end -- the block has closed
        last = j
      end
      while last > i and util.is_blank(lines[last]) do
        last = last - 1
      end
      local start = i
      for k = i, 1, -1 do
        if FUNCTION:test(lines[k]) then
          start = k
          break
        end
      end
      local _, _, g = FUNCTION_NAME:find(lines[start])
      out[#out + 1] = {
        line = i,
        text = text,
        last_line = last,
        code = util.trim_end(util.join(lines, i + 1, last)),
        function_text = util.join(lines, start, last),
        name = g and g[1] or nil,
      }
    end
  end
  return out
end

--- The named tests in [lines] that call the goal's function: what the learner says it should do.
function M.tests(lines, goal)
  if not goal.name then return {} end
  local call = regex.new("\\b" .. goal.name .. "\\s*\\(")
  local out = {}
  for i, l in ipairs(lines) do
    local _, _, g = TEST:find(l)
    if g then
      local indent = util.indent_of(l)
      local stop
      for j = i + 1, #lines do
        if util.starts_with(lines[j], indent .. "}") then
          stop = j
          break
        end
      end
      if stop then
        local text = util.join(lines, i, stop)
        local brace = text:find("{", 1, true)
        if call:test(text:sub(brace + 1)) then out[#out + 1] = { name = g[1], text = text } end
      end
    end
  end
  return out
end

local function header_of(goal)
  for _, l in ipairs(util.lines(goal.function_text)) do
    if FUNCTION:test(l) then return l end
  end
  return nil
end

local function returns_of(header)
  local after = header:match(".*%)(.*)$") or ""
  return util.trim(after:match("^([^{]*)") or "")
end

--- A test to start from, for the goal's function, as RSpec's `expect(...).to eq(...)` would be.
function M.test_template(goal)
  local name = goal.name or "yourFunction"
  local header = header_of(goal)
  local returns = header and returns_of(header) or ""
  local expect = (util.ends_with(returns, "u8") and returns:find("[]", 1, true)) and "expectEqualStrings" or "expectEqual"
  local call = util.starts_with(returns, "!") and ("try " .. name .. "(...)") or (name .. "(...)")
  return 'test "' .. name .. '" {\n    try std.testing.' .. expect .. "(what_you_expect, " .. call .. ");\n}"
end

--- A case the learner's tests don't try yet, as a question and a test line to start from: an empty input
--- when the function takes a slice, no answer when it returns an optional, a failure when it returns an
--- error. From the function's header alone, so it needs no model. The edge cases are where code goes wrong.
function M.missing_test(goal, tests)
  local name = goal.name
  if not name then return nil end
  local header = header_of(goal)
  if not header then return nil end
  local inside = header:match("%((.*)%)") or ""
  local params = {}
  for _, p in ipairs(vim.split(inside, ",", { plain = true })) do
    p = util.trim(p)
    local colon = p:find(":", 1, true)
    if colon then
      local pname = util.trim(util.trim(p:sub(1, colon - 1)):gsub("^comptime ", ""))
      params[#params + 1] = { pname, util.trim(p:sub(colon + 1)) }
    end
  end
  local returns = returns_of(header)
  local text = table.concat(util.map(tests, function(t)
    local b = t.text:find("{", 1, true)
    return b and t.text:sub(b + 1) or t.text
  end), "\n")
  local method = params[1] and params[1][1] == "self"
  local args = method and vim.list_slice(params, 2) or params
  local function call(empty)
    local values = util.map(args, function(a)
      local type = a[2]
      if util.ends_with(type, "Allocator") then return "std.testing.allocator" end
      if empty and (type == "[]u8" or type:match("^%[%]const%s+u8$")) then return '""' end
      if empty and util.starts_with(type, "[]") then return "&.{}" end
      return "..."
    end)
    return (method and "value." or "") .. name .. "(" .. table.concat(values, ", ") .. ")"
  end
  local unwrap = util.starts_with(returns, "!") and "try " or ""
  local slice
  for _, a in ipairs(args) do
    if util.starts_with(a[2], "[]") then
      slice = a
      break
    end
  end
  if slice and not text:find('""', 1, true) and not text:find("&.{}", 1, true) and not text:find("&[_]", 1, true) then
    return "Your tests don't try an empty " .. slice[1] .. " yet. What should `" .. name .. "` give for one?",
      "    try std.testing.expectEqual(what_you_expect, " .. unwrap .. call(true) .. ");"
  end
  if util.starts_with(returns:gsub("^!", ""), "?") and not text:find("null", 1, true) then
    return "`" .. name .. "` can give `null`, but no test checks when. Which input has no answer?",
      "    try std.testing.expect(" .. unwrap .. call(false) .. " == null);"
  end
  if util.starts_with(returns, "!") and not text:find("expectError", 1, true) and not text:find("isError", 1, true) then
    return "`" .. name .. "` can fail, but no test checks when. Which input should give an error?",
      "    try std.testing.expectError(error.WhatGoesWrong, " .. call(false) .. ");"
  end
  return nil
end

--- The goal whose comment or code is on 1-based [line], if any.
function M.at(lines, line)
  local found
  for _, g in ipairs(M.find(lines)) do
    if line >= g.line and line <= g.last_line then found = g end
  end
  return found
end

--- Who asks again for the same goal and code gets the same step.
function M.key(goal)
  return goal.text .. "\n" .. table.concat(util.map(util.lines(goal.code), util.trim), "\n")
end

local function same(a, b)
  return a:gsub("%s", "") == b:gsub("%s", "")
end

local function written_lines(goal)
  local out = {}
  for k, l in ipairs(util.lines(goal.code)) do
    if not util.is_blank(l) and not util.starts_with(util.trim(l), "//") then out[#out + 1] = { index = k, value = l } end
  end
  return out
end

local function std_names(code)
  return util.unique(util.map(STD_NAME:find_all(code), function(m) return code:sub(m[1], m[2]) end))
end

--- The next step of [plan] for the learner's code, or nil if the learner wrote something the plan doesn't
--- have: { done, step, names, example, after, replaces }. The learner's lines must be the plan's, in
--- order, with lines of the plan missing. The step's line goes after line [after] of the file.
function M.step(goal, plan)
  local written = written_lines(goal)
  local at = 1
  local after = goal.line
  for _, line in ipairs(plan.lines) do
    if at <= #written and same(written[at].value, line.code) then
      after = goal.line + written[at].index
      at = at + 1
    else
      if at <= #written and not util.any(plan.lines, function(p) return same(p.code, written[at].value) end) then
        return nil
      end
      return { done = false, step = line.explain, names = std_names(line.code), example = line.code, after = after }
    end
  end
  if at <= #written then return nil end
  return { done = true, step = "Your code has every line of a solution that passes your tests.", names = {}, example = "", after = after }
end

function M.plan_key(goal, tests)
  return goal.text .. "\n" .. table.concat(util.map(tests, function(t) return t.text end), "\n")
end

--- The next step if the plan made for an earlier version of this code still fits.
function M.cached(goal, tests)
  local plan = plans[M.plan_key(goal, tests)]
  return plan and M.step(goal, plan) or nil
end

--- A fresh plan that doesn't keep a line the learner wrote, as after a new test that line fails: which
--- line has to change, and what the plan has in its place.
function M.rework(goal, plan)
  local written = written_lines(goal)
  local position, wrong
  for p, w in ipairs(written) do
    if not util.any(plan.lines, function(l) return same(l.code, w.value) end) then
      position, wrong = p, w
      break
    end
  end
  if not position then return nil end
  local instead = plan.lines[position]
  if not instead then return nil end
  local number = goal.line + wrong.index
  return {
    done = false,
    step = "To pass all your tests, line " .. number .. " has to change: " .. instead.explain,
    names = std_names(instead.code),
    example = instead.code,
    after = number,
    replaces = number,
  }
end

function M.remember(key, plan)
  if not plans[key] then plan_order[#plan_order + 1] = key end
  plans[key] = plan
  if not store_file then return end
  while #plan_order > STORED_PLANS do
    local oldest = table.remove(plan_order, 1)
    if oldest == key then
      plan_order[#plan_order + 1] = key
    else
      plans[oldest] = nil
    end
  end
  local stored = vim.empty_dict()
  for k, v in pairs(plans) do
    stored[k] = v
  end
  pcall(util.write_json, store_file, stored)
end

--- Keeps plans in [dir] between sessions. A plan is only right for the zig and the model it was made
--- with, so each pair has its own file; switching to another pair loads that one's plans.
function M.use_store(dir, version, model)
  local file = dir .. "/plans-" .. vim.fn.sha256(version .. "\n" .. model):sub(1, 12) .. ".json"
  if file == store_file then return end
  store_file = file
  plans, plan_order = {}, {}
  local stored = util.read_json(file)
  if type(stored) == "table" then
    for k, p in pairs(stored) do
      if type(p) == "table" and type(p.lines) == "table" and #p.lines > 0
        and not util.any(p.lines, function(l) return type(l.code) ~= "string" or type(l.explain) ~= "string" end) then
        plans[k] = p
        plan_order[#plan_order + 1] = k
      end
    end
  end
end

function M.forget()
  plans, plan_order, made_for, pending = {}, {}, {}, {}
  store_file = nil
end

function M.is_planning()
  return next(pending) ~= nil
end

--- [make]'s plan for [key] (inside async.run), unless one is under way already: then that one's.
local function plan_once(key, make)
  local running = pending[key]
  if running then
    local ok, plan = async.await(function(cb)
      table.insert(running.waiters, cb)
    end)
    if not ok then error(plan, 0) end
    return plan
  end
  local mine = { waiters = {} }
  pending[key] = mine
  local ok, plan = pcall(make)
  if ok and plan then M.remember(key, plan) end
  pending[key] = nil
  for _, cb in ipairs(mine.waiters) do
    cb(ok, plan)
  end
  if not ok then error(plan, 0) end
  return plan
end

--- The file with the goal's code replaced by [code].
function M.with_code(goal, source, code)
  local out = vim.list_slice(source, 1, goal.line)
  vim.list_extend(out, code)
  vim.list_extend(out, vim.list_slice(source, goal.last_line + 1))
  return out
end

--- Where the string a test expected and the one the code made differ, in words: a model reads past a
--- trailing comma in two strings shown one above the other.
function M.string_difference(failures)
  local lines = util.lines(failures)
  local expected_at, found_at
  for i, l in ipairs(lines) do
    if not expected_at and l:find("expected this output", 1, true) then expected_at = i end
  end
  if not expected_at then return nil end
  for i, l in ipairs(lines) do
    if not found_at and l:find("instead found this", 1, true) then found_at = i end
  end
  if not found_at or found_at <= expected_at then return nil end
  local expected = util.join(lines, expected_at + 1, found_at - 1)
  local found_lines = {}
  for i = found_at + 1, #lines do
    if util.starts_with(lines[i], "FAIL") or util.starts_with(lines[i], "at: ") then break end
    found_lines[#found_lines + 1] = lines[i]
  end
  local found = table.concat(found_lines, "\n")
  local function shown(text)
    return '"' .. text:gsub("\n", "\\n") .. '"'
  end
  local start = "The string your code made is " .. shown(found) .. " (" .. #found .. " characters); the test expects "
    .. shown(expected) .. " (" .. #expected .. "). "
  if util.starts_with(found, expected) then
    return start .. "Yours has " .. shown(found:sub(#expected + 1)) .. " too many at the end."
  elseif util.starts_with(expected, found) then
    return start .. "Yours is missing " .. shown(expected:sub(#found + 1)) .. " at the end."
  end
  local at = #expected + 1
  for i = 1, #expected do
    if i > #found or expected:sub(i, i) ~= found:sub(i, i) then
      at = i
      break
    end
  end
  return start .. "They first differ at character " .. at .. ": the test has " .. shown(expected:sub(at, at + 9))
    .. ", yours has " .. shown(found:sub(math.min(at, #found + 1), math.min(at, #found + 1) + 9)) .. "."
end

--- [plan] indented from [base] by its braces, whatever indentation the model gave it: the goal's code is
--- found by its indentation, so a line the learner types at the model's column 0 would be outside it.
function M.indented(plan, base)
  local depth = 0
  local out = {}
  -- A "}" that closes nothing the plan opened is the function's own, already in the file.
  for _, line in ipairs(plan.lines) do
    local code = util.trim(line.code)
    local bare = M.strip_literals(code)
    if not (bare == "}" and depth == 0) then
      local _, opens = bare:gsub("{", "")
      local _, closes = bare:gsub("}", "")
      local starts_closed = util.starts_with(bare, "}")
      if starts_closed then depth = math.max(0, depth - 1) end
      local indent = base .. string.rep("    ", depth)
      depth = math.max(0, depth + opens - closes + (starts_closed and 1 or 0))
      out[#out + 1] = { code = indent .. code, explain = line.explain }
    end
  end
  return { lines = out }
end

--- [code] without its string and char literals and its comment.
function M.strip_literals(code)
  local out = {}
  local i = 1
  while i <= #code do
    local c = code:sub(i, i)
    if c == '"' or c == "'" then
      local j = i + 1
      while j <= #code do
        local d = code:sub(j, j)
        if d == "\\" then
          j = j + 2
        elseif d == c then
          break
        else
          j = j + 1
        end
      end
      if j > #code then
        out[#out + 1] = code:sub(i) -- unclosed: kept, as the original's regex leaves it
        break
      end
      i = j + 1
    elseif code:sub(i, i + 1) == "//" then
      break
    else
      out[#out + 1] = c
      i = i + 1
    end
  end
  return table.concat(out)
end

--- The functions this Zig's std has for the parts a beginner's goal mostly needs: the model's memory of
--- std is of older versions.
function M.std_names(std)
  local rows = {}
  for _, owner in ipairs(STD_OWNERS) do
    local members = std:current_members(owner)
    if members then
      local names = {}
      for _, m in ipairs(members) do
        local sig = m[2]:gsub("^%s+", "")
        if util.starts_with(sig, "pub fn") or util.starts_with(sig, "fn") then names[#names + 1] = m[1] end
      end
      names = util.unique(names)
      if #names > 0 then rows[#rows + 1] = "std." .. owner .. ": " .. table.concat(names, ", ") end
    end
  end
  return "The functions this Zig's standard library has (use these names, not older ones):\n" .. table.concat(rows, "\n")
end

--- The std functions named by a Ruby call in the goal, with their signatures: "like Ruby's
--- words.join(", ")" is `std.mem.join`. A small model writes the loop by hand when it only has the name
--- in a long list. Only a method the goal shows called: "count" in the goal's own words would offer
--- std.mem.count to a goal that counts vowels.
function M.goal_functions(std, goal_text)
  local words = {}
  for w in goal_text:gmatch("%.([%a_][%w_]*)%(") do
    words[w:lower()] = true
  end
  local found = {}
  for _, owner in ipairs(STD_OWNERS) do
    local members = std:current_members(owner) or {}
    for _, m in ipairs(members) do
      if words[m[1]:lower()] and util.starts_with(m[2]:gsub("^%s+", ""), "pub fn") then
        found[#found + 1] = "std." .. owner .. ": " .. util.trim(m[2])
      end
    end
  end
  found = util.unique(found)
  if #found == 0 then return nil end
  return "Standard library functions named in the goal:\n" .. table.concat(found, "\n")
end

--- [code] split at its newlines, except those inside a '...' or "..." literal: there it is the model's
--- '\n' that JSON decoded, and it goes back to '\n'.
function M.code_lines(code)
  local lines = {}
  local line = {}
  local quote
  local i = 1
  local function current()
    return table.concat(line)
  end
  while i <= #code do
    local c = code:sub(i, i)
    if c == "\n" and quote then
      line[#line + 1] = "\\n"
    elseif c == "\n" then
      lines[#lines + 1] = current()
      line = {}
    elseif quote and c == "\\" and i < #code then
      line[#line + 1] = c .. code:sub(i + 1, i + 1)
      i = i + 1
    elseif quote and c == quote then
      quote = nil
      line[#line + 1] = c
    elseif not quote and (c == '"' or c == "'") and not util.starts_with(current():gsub("^%s+", ""), "//") then
      quote = c
      line[#line + 1] = c
    else
      line[#line + 1] = c
    end
    i = i + 1
  end
  lines[#lines + 1] = current()
  return lines
end

local function parse(answer)
  local ok, decoded = pcall(vim.json.decode, answer, { luanil = { object = true, array = true } })
  if not ok or type(decoded) ~= "table" or type(decoded.lines) ~= "table" then return nil end
  local lines = {}
  for _, o in ipairs(decoded.lines) do
    if type(o) ~= "table" or type(o.code) ~= "string" or type(o.explain) ~= "string" then return nil end
    local explain = util.trim(o.explain)
    -- The model sometimes gives a whole block as one line: each of its lines is a step of its own.
    for _, l in ipairs(M.code_lines(o.code)) do
      if not util.is_blank(l) then
        lines[#lines + 1] = { code = util.trim_end(l), explain = util.trim(l) == "}" and "Close the block." or explain }
      end
    end
  end
  if #lines == 0 then return nil end
  return { lines = lines }
end

M.SYSTEM = table.concat({
  "Someone who knows Ruby is learning Zig VERSION. They wrote a goal as a `// goal:` comment in a function,",
  "and tests that say what the function should do, and will type the code for it themselves, one line at a",
  "time; you write the solution they will be guided through, which must pass their tests. Write every line that goes under the `// goal:` comment, through the last line of the",
  "function before its closing brace: keep the lines they already wrote, unchanged and in order, and add",
  "what is missing. Use Zig VERSION's standard library as it is now, not older versions. Don't declare a",
  "name the function or file already has.",
  'For each line give "code": the line, indented as in the function; and "explain": what the line does,',
  "in one plain sentence without code, saying how Ruby would do it when that helps.",
  'Answer as JSON: {"lines": [{"code": "...", "explain": "..."}]}.',
}, "\n")

M.SCHEMA = {
  type = "object",
  properties = {
    lines = {
      type = "array",
      items = {
        type = "object",
        properties = { code = { type = "string" }, explain = { type = "string" } },
        required = { "code", "explain" },
      },
    },
  },
  required = { "lines" },
}

--- After the tests fail: "work" comes first, so the model works out each test's answer before it writes
--- the code again. Asked for from the start, it changed first answers that were right without it.
M.SCHEMA_WITH_WORK = {
  type = "object",
  properties = { work = { type = "string" }, lines = M.SCHEMA.properties.lines },
  required = { "work", "lines" },
}

local function log(text)
  if M.log then M.log(text) end
end

--- A plan that compiles with the file and passes the learner's tests (inside async.run), or nil. The
--- model writes it; each time it doesn't compile, the model gets zig's errors with what this Zig's std
--- really has (the signatures of the names it got wrong) and the idea behind the error; each time the
--- tests fail, their output and each check; it then writes the plan again, up to 6 times.
--- [ctx] is { ollama, zig (a compiler), std (a stdapi or nil), version }.
function M.make_plan(goal, source, tests, ctx)
  local std, zig, ollama = ctx.std, ctx.zig, ctx.ollama
  local system = M.SYSTEM:gsub("VERSION", ctx.version)
  if std then system = system .. "\n\n" .. M.std_names(std) end
  local named = std and M.goal_functions(std, goal.text) or nil
  local messages = {
    { role = "system", content = system },
    { role = "user", content = "Goal: " .. goal.text .. "\n\n" .. (named and (named .. "\n\n") or "")
      .. "The function so far (the goal is the `// goal:` comment):\n" .. goal.function_text
      .. "\n\nThe learner's tests, which the code must pass:\n"
      .. table.concat(util.map(tests, function(t) return t.text end), "\n\n") },
  }
  -- Errors the file has anyway, outside this function: a plan may leave those, and nothing else.
  local function_start = goal.last_line - #util.lines(goal.function_text) + 1
  local existing = {}
  for _, e in ipairs(zig:check(table.concat(source, "\n")).errors) do
    if e.line < function_start or e.line > goal.last_line then existing[e.message] = true end
  end
  -- The types the function receives, like the allocator: where alloc and dupe are.
  local header = ""
  for k = goal.line, 1, -1 do
    if FUNCTION:test(source[k]) then
      header = source[k]
      break
    end
  end
  local param_types = util.map(PARAM_STD_TYPE:find_all(header), function(m) return m[3][1] end)
  local base = util.indent_of(source[goal.line])
  local names = util.map(tests, function(t) return t.name end)
  local last_failures
  for attempt = 1, ATTEMPTS do
    local answer = ollama:chat(messages, last_failures and M.SCHEMA_WITH_WORK or M.SCHEMA, attempt == 1 and 0.0 or 0.3, 2000)
    local parsed = parse(answer)
    if not parsed then return nil end
    local plan = M.indented(parsed, base)
    messages[#messages + 1] = { role = "assistant", content = answer }
    local file = M.with_code(goal, source, util.map(plan.lines, function(l) return l.code end))
    -- Anything new counts, also an error zig reports inside std for a call in the plan.
    local errors = util.filter(zig:check(table.concat(file, "\n")).errors, function(e) return not existing[e.message] end)
    local okw, decoded = pcall(vim.json.decode, answer)
    local work = okw and type(decoded) == "table" and type(decoded.work) == "string" and decoded.work or ""
    log("attempt " .. attempt .. ":\nwork: " .. work .. "\n" .. table.concat(util.map(plan.lines, function(l) return l.code end), "\n")
      .. "\n" .. table.concat(util.map(errors, function(e) return "!! " .. e.line .. ": " .. e.message end), "\n"))
    if #errors == 0 then
      -- It compiles: does it do what the learner's tests say?
      local run = zig:run_tests(table.concat(file, "\n"), names)
      log("tests: " .. (run.passed and "pass" or run.failures))
      if run.passed then return plan end
      -- The same failure again: tweaking that plan isn't working.
      local again = run.failures == last_failures
      last_failures = run.failures
      local difference = M.string_difference(run.failures)
      messages[#messages + 1] = { role = "user", content = "That compiles, but the learner's tests fail:\n" .. run.failures
        .. (difference and ("\n" .. difference) or "")
        .. (again and "\nYour last two plans failed the same way: write it a different way, for example with a function from the standard library list." or "")
        .. "\nFirst, in \"work\", take each check in turn: what the goal asks the function to give for that input and why, "
        .. "and what your code does instead. Then give all the lines again, fixed. "
        .. "Answer as JSON: {\"work\": \"...\", \"lines\": [{\"code\": \"...\", \"explain\": \"...\"}]}." }
    else
      local told = {}
      local parts = {}
      for n = 1, math.min(MAX_ERRORS, #errors) do
        local e = errors[n]
        local line = util.trim(file[e.line] or "")
        local facts = ""
        if std then
          local okf, f = pcall(std.facts, std, e.message, line, e.hints, param_types)
          if okf and f and not told[f] then
            told[f] = true
            facts = "\nWhat this Zig's standard library has:\n" .. f
          end
        end
        -- The language rule behind it, as the learner would be taught it.
        local idea = concepts.find(e, file)
        parts[#parts + 1] = 'line "' .. line .. '": ' .. e.message .. (idea and ("\nWhy: " .. idea.explain) or "") .. facts
          .. M.current_way(e, file, zig, existing)
      end
      local feedback = table.concat(parts, "\n\n")
      log("feedback:\n" .. feedback)
      messages[#messages + 1] = { role = "user", content = "That doesn't compile:\n" .. feedback .. "\n"
        .. "Use only names and signatures shown here or in the list of functions. Give all the lines again, fixed." }
    end
  end
  return nil -- a plan that isn't checked isn't taught
end

--- The line written the way this Zig writes it, when a mechanical update of old code (a cast that took
--- the type first, a renamed std function) makes the error go: the model remembers older Zig. It is
--- told, not changed for it, so the line keeps what it meant. Inside async.run.
function M.current_way(e, file, zig, existing)
  local line = file[e.line]
  if not line then return "" end
  local candidates = migrations.line(line)
  for n = 1, math.min(MIGRATION_TRIES, #candidates) do
    local changed = vim.list_slice(file, 1, #file)
    changed[e.line] = candidates[n]
    local errors = util.filter(zig:check(table.concat(changed, "\n")).errors, function(x) return not existing[x.message] end)
    if not util.any(errors, function(x) return x.line == e.line end) then
      return "\nThis Zig writes it: `" .. util.trim(candidates[n]) .. "`"
    end
  end
  return ""
end

--- The next step (inside async.run): from the goal's plan if the learner's code still follows it,
--- otherwise from a new plan written from the learner's code and checked with [source] (the file's lines).
function M.next(goal, source, ctx)
  local tests = M.tests(source, goal)
  assert(#tests > 0, "a goal needs a test first")
  local cached = M.cached(goal, tests)
  if cached then return cached end
  local key = M.plan_key(goal, tests)
  -- The plan was made for this very code and changes one of its lines: that again, without the model.
  if plans[key] and made_for[key] == M.key(goal) then
    local r = M.rework(goal, plans[key])
    if r then return r end
  end
  -- A plan under way, started ahead or by an earlier request: it may fit this code.
  if pending[key] then
    pcall(plan_once, key, function() end)
    cached = M.cached(goal, tests)
    if cached then return cached end
  end
  local plan = plan_once(key, function() return M.make_plan(goal, source, tests, ctx) end)
  if not plan then return nil end
  made_for[key] = M.key(goal)
  return M.step(goal, plan) or M.rework(goal, plan)
end

--- Starts working out the plan for [goal] in the background, so that the first step is ready when asked
--- for: when the goal has a test that checks something, no plan yet, and no other plan is being worked
--- out (one at a time, as the model is). [make_ctx] gives the context, inside async.run.
function M.prefetch(goal, source, make_ctx)
  local tests = M.tests(source, goal)
  if not util.any(tests, function(t) return t.text:find("expect", 1, true) ~= nil end) or M.is_planning() then return false end
  local key = M.plan_key(goal, tests)
  if plans[key] then return false end
  async.run(function()
    local ctx = make_ctx()
    plan_once(key, function() return M.make_plan(goal, source, tests, ctx) end)
  end, function() end)
  return true
end

---------------------------------------------------------------------------------------------------
-- The code action on a goal: the next step, a little at a time like the mistakes: the step in words,
-- then the std names it uses, then the line. The learner types it; the next request asks about the code
-- as it is then, as the step's key is the goal and its code.

local AGAIN = learning.AGAIN

local function help_key(goal)
  return "goal\n" .. M.key(goal)
end

function M.help_title(goal, tests)
  if #tests == 0 then return "Goal: what should it do? Write a test first" end
  local step = M.cached(goal, tests)
  local level = learning.level(help_key(goal))
  if not step or step.done or level == 0 then return "Goal: what's my next step?" end
  if level == 1 and #step.names > 0 then return "Goal: which part of std does it use?" end
  return "Goal: show me the line"
end

--- Before any step: what the function should do, as a test, which is also what each step is checked against.
function M.test_first(goal)
  return "First say what `" .. (goal.name or "the function") .. "` should do, with an example or two: a test, "
    .. "like RSpec's `expect(...).to eq(...)`. Put it below the function:\n\n```zig\n" .. M.test_template(goal) .. "\n```\n\n"
    .. "*Then `zig test` your file to see it fail, and use the code action here for the first step. "
    .. "The steps I give are checked against your tests.*"
end

function M.first(goal, tests, step)
  if step.done then
    local question, test = M.missing_test(goal, tests)
    local more
    if question then
      more = "\n\n" .. question .. "\n\n```zig\n" .. test .. "\n```\n\n"
        .. "*Add it to a test, then use the code action here: the steps are checked against it too.*"
    else
      more = "\n\n*Run `zig test` to see them pass.*"
    end
    return "**Done.** " .. step.step .. more
  end
  learning.set_level(help_key(goal), 1)
  local nxt = #step.names > 0 and "which part of std it uses" or "the line"
  return step.step .. "\n\n*" .. AGAIN .. ": " .. nxt .. "*"
end

function M.names(step)
  return "You'll need " .. table.concat(util.map(step.names, function(n) return "`" .. n .. "`" end), ", ") .. ".\n\n*"
    .. AGAIN .. ": the line*"
end

function M.line(step)
  if util.is_blank(step.example) then
    return "I couldn't find a line for this that I'm sure exists in this Zig's standard library."
  end
  return (step.replaces and ("In place of line " .. step.replaces .. ":") or ("After line " .. step.after .. ":"))
    .. "\n\n```zig\n" .. util.trim(step.example) .. "\n```\n\n"
    .. "*Type it yourself (or your own version), then use the code action again for the next step.*"
end

--- Takes the step on [goal]: [show](markdown) now, or once the model has answered (then [busy]() is
--- called first). [source] is the file's lines; [make_ctx]() gives the context inside async.run.
function M.help(goal, source, make_ctx, show, busy)
  local tests = M.tests(source, goal)
  if #tests == 0 then return show(M.test_first(goal)) end
  local key = help_key(goal)
  local step = M.cached(goal, tests)
  local level = learning.level(key)
  if not step then
    if busy then busy() end
    async.run(function()
      return M.next(goal, source, make_ctx())
    end, function(err, result)
      if result then
        show(M.first(goal, tests, result))
      elseif err then
        show("The model didn't answer: " .. tostring(err):match("^[^\n]*"))
      else
        show("I couldn't work out a solution that compiles and passes your tests, so I have no step to give. "
          .. "Try saying the goal another way, or a simpler test first.")
      end
    end)
    return
  end
  if step.done or level == 0 then return show(M.first(goal, tests, step)) end
  if level == 1 and #step.names > 0 then
    learning.advance(key)
    return show(M.names(step))
  end
  learning.set_level(key, 2)
  return show(M.line(step))
end

return M
