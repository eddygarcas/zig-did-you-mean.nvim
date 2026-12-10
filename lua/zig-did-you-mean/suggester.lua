-- Fixes for a line that doesn't compile (a port of Suggester.kt): saved fixes first, then mechanical
-- updates of older code, then a local model, whose answers are kept only if the compiler accepts them.
-- When no change to the line alone works, the model rewrites the whole function (up to 60 lines).
-- Runs inside async.run: zig and Ollama run as processes.
--
-- A suggestion is { line, original, replacement, reason, error, offset }: usually one line is replaced;
-- a whole function when [original] has several lines, starting at [line], with the error [offset] lines
-- further down. [error] is zig's message, which with [original] identifies the saved fix.
local util = require("zig-did-you-mean.util")
local regex = require("zig-did-you-mean.regex")
local functions = require("zig-did-you-mean.functions")
local migrations = require("zig-did-you-mean.migrations")
local fixes = require("zig-did-you-mean.fixes")
local skills_mod = require("zig-did-you-mean.skills")
local zigc = require("zig-did-you-mean.zig")

local M = {}

local Stage = zigc.Stage
local ATTEMPTS = 3
local FUNCTION_ATTEMPTS = 3
local MAX_FUNCTION_LINES = 60

M.MIGRATED = "This was written for an older Zig; this is the current form."
M.UNMANAGED = "This type no longer keeps its allocator: it starts as .empty, and each call "
  .. "that allocates takes the allocator."
M.FORMAT_METHOD = "Since Zig 0.15 a format method takes only the value and a *std.Io.Writer; "
  .. "print it with {f}."
local KEEP_TEXT = "Keep the text inside the strings as it is; only the {} placeholders may change."

local MANAGED_GONE = regex.new([[^root source file struct 'std' has no member named '(Auto|String)ArrayHashMap'$]])
local PARAM_STD_TYPE = regex.new([[:\s*(?:\*|\?|const\s+)*std\.([\w.]+)]])
local FN_HEADER = regex.new([[^\s*(?:pub\s+)?(?:(?:export|extern|inline|noinline)\s+)*fn\s+\w+\s*\(]])
local STRING = regex.new([["(?:[^"\\]|\\.)*"]])
local CHAR = regex.new([['([^'\\]|\\.)']])
-- `{d}`, a line end, or a C printf specifier (`%d`, `%5.2f`), which becomes a `{}` placeholder.
local PLACEHOLDER = regex.new([=[\{[^{}]*}|\\n|%[-+ #0]*\d*(?:\.\d+)?[diouxXeEfgGcsp]]=])
local DECLARED = regex.new([[^\s*(?:var|const)\s+(\w+)]])
local CALLED = regex.new([[\.(\w+)\(]])
local CODE_SPAN = regex.new("`[^`\n]+`")
local INIT_TYPE = regex.new([['([\w.]+?)(?:\(.*?\))?']])
local PARAM_NAME = regex.new([[^(?:comptime\s+|noalias\s+)?(\w+)\s*:]])

local rules
local function RULES()
  rules = rules or util.read_file(util.root() .. "/data/zig-rules.md") or ""
  return rules
end
--- The rules for this Zig that override what models remember (data/zig-rules.md).
M.rules = RULES

M.SYSTEM = "Infer what the programmer MEANT and return the corrected text for "
  .. "ONLY the marked line (no line number, no marker). Keep names and intent. In 'reason', explain the "
  .. "mistake in one short sentence. The rules below override what you remember.\n"
M.FUNCTION_SYSTEM = "The marked line fails to compile, and no change to that line alone fixes it: usually the function "
  .. "uses an API the way an older Zig did, and the lines using it must change with it. Return the whole "
  .. "function, from its first line to its closing brace, rewritten so it compiles: change the marked line, "
  .. "and every other line that uses what it declares the old way, following the real signatures given. "
  .. "Keep the first line "
  .. "(the signature) exactly as it is, keep names and intent, and change only what must change. "
  .. "In 'reason', explain the mistake in one short sentence. The rules below override what you remember.\n"
local SCHEMA = {
  type = "object",
  properties = { replacement = { type = "string" }, reason = { type = "string" } },
  required = { "replacement", "reason" },
}
local FUNCTION_SCHEMA = {
  type = "object",
  properties = { ["function"] = { type = "string" }, reason = { type = "string" } },
  required = { "function", "reason" },
}

local function message(role, content)
  return { role = role, content = content }
end

local function slice(list, from, to)
  local out = {}
  for i = from, to do
    out[#out + 1] = list[i]
  end
  return out
end

--- [lines] with lines [from]..[to] replaced by [new].
local function splice(lines, from, to, new)
  local out = slice(lines, 1, from - 1)
  vim.list_extend(out, new)
  vim.list_extend(out, slice(lines, to + 1, #lines))
  return out
end

---------------------------------------------------------------------------------------------------
-- Text helpers (public for the tests).

--- Splits off a trailing `//` comment that isn't inside a string or character literal.
M.split_comment = util.split_comment

--- Models often drop a line's final ';' or ',' (a struct field, an argument) and its comment, which
--- makes a good fix fail to compile or lose the programmer's note.
function M.restore_ending(code, original)
  if code == "" then return code end
  local old_code, old_comment = util.split_comment(original)
  local new_code, new_comment = util.split_comment(code)
  local result = util.trim_end(new_code)
  local last = util.trim_end(old_code):sub(-1)
  if (last == ";" or last == ",") and result ~= "" and not (";,{([" ):find(result:sub(-1), 1, true) then
    result = result .. last
  end
  if new_comment then return result .. new_code:sub(#util.trim_end(new_code) + 1) .. new_comment end
  if old_comment then return result .. old_code:sub(#util.trim_end(old_code) + 1) .. old_comment end
  return result
end

local function strip_placeholders(s)
  return migrations.re_gsub(PLACEHOLDER, s, function() return "" end)
end

--- Whether [replacement] keeps the text of [original]'s strings: the compiler can't tell `"hi {s}"`
--- from `"hi {s}??"`. Format placeholders and line ends may change (`{}` to `{s}`, print adding `\n`).
function M.keeps_text(original, replacement)
  -- A one-character string may become that character: "0" ** 100 is @splat('0').
  local kept = {}
  for _, m in ipairs(STRING:find_all(replacement)) do
    kept[strip_placeholders(replacement:sub(m[1], m[2]))] = true
  end
  for _, m in ipairs(CHAR:find_all(replacement)) do
    kept['"' .. (m[3][1] or "") .. '"'] = true
  end
  for _, m in ipairs(STRING:find_all(original)) do
    if not kept[strip_placeholders(original:sub(m[1], m[2]))] then return false end
  end
  return true
end

--- The model's function with its own common indentation replaced by [indent], the original's.
function M.reindent(code, indent)
  local lines = util.lines((util.trim_end(code):gsub("\r\n", "\n")))
  while #lines > 0 and util.is_blank(lines[1]) do
    table.remove(lines, 1)
  end
  local common
  for _, l in ipairs(lines) do
    if not util.is_blank(l) then
      local w = #util.indent_of(l)
      if not common or w < common then common = w end
    end
  end
  common = common or 0
  return table.concat(util.map(lines, function(l)
    if util.is_blank(l) then return "" end
    return indent .. l:sub(common + 1)
  end), "\n")
end

--- The parameter list of a function's first line, without spacing.
local function parameters(line)
  local open = line:find("(", 1, true)
  if not open then return nil end
  local close = migrations.matching(line, open)
  if not close then return (line:sub(open):gsub("%s", "")) end
  return (line:sub(open, close):gsub("%s", ""))
end

--- The parameters' names, in order: callers rely on them, while a type may be what is wrong (`name: string`).
local function parameter_names(line)
  local list = parameters(line)
  if not list then return nil end
  list = list:gsub("^%(", ""):gsub("%)$", "")
  return util.map(migrations.split_args(list), function(a)
    local name = a:match("^([^:]*)") or a
    name = name:gsub("^comptime", ""):gsub("^noalias", "")
    return name
  end)
end

local function is_function(s)
  return s.original:find("\n", 1, true) ~= nil
end
M.is_function = is_function

--- Lines of the replacement that the original didn't have.
function M.changed_lines(s)
  local new = util.lines(s.replacement)
  for _, old in ipairs(util.lines(s.original)) do
    for i, l in ipairs(new) do
      if l == old then
        table.remove(new, i)
        break
      end
    end
  end
  return #new
end

--- What the fix is called: a one-line fix shows the new line; a function fix, how much of it changes.
function M.title(s)
  if not is_function(s) then return "Did you mean: " .. util.trim(s.replacement) end
  local name = s.original:match("%f[%w_]fn%s+([%w_]+)") or "the function"
  local n = M.changed_lines(s)
  return "Did you mean: rewrite " .. name .. " the current way (" .. (n == 1 and "1 line changes" or (n .. " lines change")) .. ")"
end

local function problem(stage, err)
  if stage == Stage.OUTDATED then
    return "This line compiles, but uses something the standard library marks as deprecated. "
      .. "Rewrite it the current way. The standard library's note:\n" .. err.message
  end
  return "Compiler error:\n" .. table.concat(vim.list_extend({ err.message }, err.hints or {}), "\n")
end

local function errors_of(check, n)
  return slice(check.errors, 1, math.min(n, #check.errors))
end

---------------------------------------------------------------------------------------------------

local Suggester = {}
Suggester.__index = Suggester

--- [ctx]: { zig (a zig.lua compiler), ollama, std (stdapi, may be nil), store (fixes store, may be nil),
--- skills (default: the built-in ones), cancelled (a function: true once the answer would be stale),
--- on_answer (the model's raw answers) }.
function M.new(ctx)
  local self = setmetatable({}, Suggester)
  self.zig, self.ollama, self.std, self.store = ctx.zig, ctx.ollama, ctx.std, ctx.store
  self.skills = ctx.skills or skills_mod.built_in()
  self.cancelled = ctx.cancelled or function() return false end
  self.on_answer = ctx.on_answer or function() end
  return self
end

--- Raised (and caught by suggest) once the buffer changed: the work would be for text that is gone.
local STALE = {}
M.STALE = STALE

function Suggester:stop_if_stale()
  if self.cancelled() then error(STALE, 0) end
end

function Suggester:check(source)
  self:stop_if_stale()
  return self.zig:check(source)
end

--- The skills for [err] in [code]: guides for this kind of mistake, chosen by what the error and code say.
function Suggester:notes(err, code)
  local text = table.concat(vim.list_extend(vim.list_extend({ err.message }, err.hints or {}), { code }), "\n")
  return skills_mod.prompt(skills_mod.select(self.skills, text))
end

function Suggester:facts(...)
  if not self.std then return nil end
  local ok, facts = pcall(self.std.facts, self.std, ...)
  return ok and facts or nil
end

--- The real signatures of what [err] names, from the learner's Zig: models remember older APIs.
function Suggester:api(err, code)
  local facts = self:facts(err.message, code, err.hints or {})
  if not facts then return "" end
  return "\n\nFrom this Zig's standard library (use these, not what you remember):\n" .. facts
end

--- The model's answer as a table, or nil for a truncated one.
function Suggester:ask(messages, temperature, max_tokens)
  self:stop_if_stale()
  local content
  if max_tokens == nil then
    content = self.ollama:chat(messages, SCHEMA, temperature)
  else
    content = self.ollama:chat(messages, FUNCTION_SCHEMA, temperature, math.min(max_tokens, 2000))
  end
  self.on_answer(content)
  local ok, decoded = pcall(vim.json.decode, content, { luanil = { object = true, array = true } })
  if ok and type(decoded) == "table" then return decoded end
  return nil
end

local function as_string(v)
  if type(v) == "string" then return v end
  if v == nil then return nil end
  return tostring(v)
end

--- A fix for [err] in [source], whose check is [check], or nil. Never raises for a stale buffer: nil.
function Suggester:suggest(source, check, err)
  local ok, result = pcall(self.suggest_line, self, source, check, err)
  if ok then return result end
  if result == STALE then return nil end
  error(result, 0)
end

function Suggester:suggest_line(source, check, err)
  local lines = util.lines(source)
  local original = lines[err.line]
  if not original or util.is_blank(original) then return nil end
  local pattern = fixes.pattern(err.message, original)
  local unchecked = false -- zig doesn't analyse this line (generic, or nothing uses it): no fix can be checked
  local store = self.store
  local function attempt(code) -- replacement, or nil and why it failed
    local replacement = util.indent_of(original) .. M.restore_ending(code, original)
    if code == "" or util.trim(replacement) == util.trim(original) then return nil, "That does not change the line." end
    -- Callers elsewhere, which aren't checked here, rely on a function's parameters.
    if FN_HEADER:test(original) and not vim.deep_equal(parameter_names(original), parameter_names(replacement)) then
      return nil, "Keep the function's parameters as they are: other code calls it with them."
    end
    if not M.keeps_text(original, replacement) then return nil, KEEP_TEXT end
    local new = vim.list_slice(lines, 1, #lines)
    new[err.line] = replacement
    local fixed = table.concat(new, "\n")
    local after = self:check(fixed)
    if zigc.is_fixed(check, after, err.line, original, fixed) then
      -- Errors zig finds before analysis (syntax, unknown names) say nothing about the rest.
      -- The probe is a statement, so only lines in a function body can be checked this way; the
      -- risk is there anyway: methods and generic functions that nothing in the file calls.
      local in_body = util.any(functions.find(new), function(f) return err.line > f.start and err.line < f.stop end)
      if check.stage < Stage.TYPES and in_body then
        self:stop_if_stale()
        if not self.zig:may_analyse(fixed, err.line, after) then
          unchecked = true
          return nil, "Zig doesn't analyse this code, so the fix can't be checked."
        end
      end
      if store and store:is_rejected(pattern.key, pattern:template(replacement)) then
        return nil, "The programmer rejected that fix."
      end
      return replacement
    end
    return nil, "That still fails: " .. table.concat(util.map(errors_of(after, 3), function(e) return e.message end), "; ")
  end

  local function suggestion(replacement, reason)
    return { line = err.line, original = original, replacement = replacement, reason = reason, error = err.message, offset = 0 }
  end

  local saved = store and store:find(pattern.key)
  if saved then
    local code = pattern:render(saved.template)
    local replacement = code and attempt(code)
    if replacement then return suggestion(replacement, pattern:render(saved.reason) or "") end
  end

  -- An unused parameter usually means the code that should use it is still written the old way:
  -- look past the error to what it hides, and fix the function for that.
  if err.message == "unused function parameter" then
    local hidden = self:hidden_behind_unused(lines, err.line)
    if not hidden then return nil end
    return self:suggest_function(source, check, hidden, "the parameter stays unused", err.line)
  end

  -- Mechanical updates of older code first: the model tends to repeat the old API it remembers.
  local candidates = migrations.for_error(original, err.message)
  vim.list_extend(candidates, migrations.line(original))
  for _, candidate in ipairs(candidates) do
    local replacement = attempt((candidate:gsub("^%s+", "")))
    if unchecked then return nil end
    if replacement then return suggestion(replacement, M.MIGRATED) end
  end
  local s = self:unmanaged(lines, check, err) or self:format_method(lines, check, err)
  if s then return s end

  local excerpt = util.excerpt(lines, err.line)
  local messages = {
    message("system", "You fix mistakes in Zig " .. self.zig:version() .. " code. " .. M.SYSTEM .. RULES()),
    message("user", problem(check.stage, err) .. self:api(err, excerpt) .. self:notes(err, excerpt)
      .. "\n\nCode (wrong line marked >>):\n" .. excerpt),
  }
  local last_problem = ""
  for round = 0, ATTEMPTS - 1 do
    -- Retries get some randomness, or the model tends to repeat itself.
    local answer = self:ask(messages, round * 0.4)
    if not answer then return nil end
    local code = util.trim(util.lines(util.trim(as_string(answer.replacement) or ""))[1] or "")
    local replacement, why = attempt(code)
    if unchecked then return nil end
    -- The model often writes an older form (@intCast(u8, x)): the rules may update its answer.
    if not replacement then
      for _, updated in ipairs(migrations.line(code)) do
        replacement = attempt((updated:gsub("^%s+", "")))
        if replacement then break end
      end
    end
    if replacement then
      local reason = as_string(answer.reason) or ""
      -- Names in `code` within the reason are blanked too, so a saved reason fits the next line's names.
      local reason_template = migrations.re_gsub(CODE_SPAN, reason, function(_, whole) return pattern:template(whole) end)
      if store then store:save(pattern.key, { template = pattern:template(replacement), reason = reason_template }) end
      return suggestion(replacement, reason)
    end
    messages[#messages + 1] = message("assistant", vim.json.encode(answer))
    messages[#messages + 1] = message("user", (why or "") .. "\nTry a different fix.")
    last_problem = why or ""
  end
  -- No change to that line alone works: older code often needs the lines using it changed too.
  return self:suggest_function(source, check, err, last_problem)
end

--- Rewrites the whole function around [err]'s line, keeping its first line (the signature, which other
--- files may rely on). Kept only if the compiler accepts it and nothing else in the file breaks.
function Suggester:suggest_function(source, check, err, line_problem, anchor)
  anchor = anchor or err.line
  local lines = util.lines(source)
  local fn = functions.at(lines, err.line)
  if not fn or fn.stop - fn.start >= MAX_FUNCTION_LINES or fn.start >= err.line then return nil end
  local original = fn.text
  local indent = util.indent_of(lines[fn.start])
  local marked_lines = {}
  for i = fn.start, fn.stop do
    marked_lines[#marked_lines + 1] = (i == err.line and ">> " or "   ") .. lines[i]
  end
  local marked = table.concat(marked_lines, "\n")
  -- The std types the function receives (`io: std.Io`) may offer what the old code called elsewhere.
  local param_types = {}
  for _, m in ipairs(PARAM_STD_TYPE:find_all(parameters(lines[fn.start]) or "")) do
    param_types[#param_types + 1] = m[3][1]
  end
  local facts = self:facts(err.message, marked, err.hints or {}, param_types)
  -- The value the broken line makes is usually used the old way further down too.
  local d = migrations.re_find(DECLARED, lines[err.line])
  local declared = d and d[3][1]
  local users = ""
  if declared then
    local uses = regex.new("\\b" .. migrations.re_escape(declared) .. "\\b")
    local found = {}
    for i = err.line + 1, fn.stop do
      if uses:test(lines[i]) then found[#found + 1] = "   " .. util.trim(lines[i]) end
    end
    users = table.concat(found, "\n")
  end
  local messages = {
    message("system", "You fix mistakes in Zig " .. self.zig:version() .. " code. " .. M.FUNCTION_SYSTEM .. RULES()),
    message("user", problem(check.stage, err)
      .. (facts and ("\n\nFrom this Zig's standard library (use these, not what you remember):\n" .. facts) or "")
      .. self:notes(err, marked)
      .. "\n\nFixing only the marked line leaves: " .. line_problem
      .. (users ~= "" and ("\n\nThese lines use `" .. declared .. "` too; check each against the signatures above:\n" .. users) or "")
      .. "\n\nFunction (wrong line marked >>):\n" .. marked),
  }
  local pattern = fixes.pattern(err.message, original)
  for round = 0, FUNCTION_ATTEMPTS - 1 do
    local answer = self:ask(messages, round * 0.4, 300 + 40 * (fn.stop - fn.start))
    if not answer then return nil end
    local code = as_string(answer["function"]) or ""
    -- Models often lose the indentation: zig fmt restores it, when the function parses on its own.
    self:stop_if_stale()
    local replacement = M.reindent(self.zig:format(code) or code, indent)
    local new_lines = util.lines(replacement)
    local why
    if util.is_blank(replacement) or replacement == original then
      why = "That does not change the function."
    elseif util.trim(new_lines[1]) ~= util.trim(lines[fn.start]) then
      why = "Keep the first line exactly as it is."
    elseif not M.keeps_text(original, replacement) then
      why = KEEP_TEXT
    elseif self.store and self.store:is_rejected(pattern.key, pattern:template(replacement)) then
      why = "The programmer rejected that fix."
    else
      local fixed_lines = splice(lines, fn.start, fn.stop, new_lines)
      local fixed = table.concat(fixed_lines, "\n")
      local after = self:check(fixed)
      if zigc.is_function_fixed(check, after, fn.start, fn.stop, fn.start + #new_lines - 1) then
        -- A function nothing uses, or a generic one, isn't analysed: the rewrite isn't checked.
        if check.stage < Stage.TYPES and #new_lines > 2 then
          self:stop_if_stale()
          if not self.zig:may_analyse(fixed, fn.start + 1, after) then return nil end
        end
        local error_message = err.message
        for _, e in ipairs(check.errors) do
          if e.line == anchor then
            error_message = e.message
            break
          end
        end
        return { line = fn.start, original = original, replacement = replacement, reason = as_string(answer.reason) or "",
          error = error_message, offset = anchor - fn.start }
      end
      -- Each failing line with the real signature of what it calls, if known.
      local rows = {}
      for _, e in ipairs(errors_of(after, 4)) do
        local text = util.trim(fixed_lines[e.line] or "")
        local signatures = {}
        for _, c in ipairs(CALLED:find_all(text)) do
          for _, f in ipairs(facts and util.lines(facts) or {}) do
            local t = util.trim(f)
            if util.starts_with(t, "pub fn " .. c[3][1] .. "(") then
              signatures[#signatures + 1] = t
              break
            end
          end
        end
        rows[#rows + 1] = "`" .. text .. "`: " .. e.message .. (#signatures > 0 and (" (" .. table.concat(signatures, "; ") .. ")") or "")
      end
      why = "That still fails:\n" .. table.concat(rows, "\n")
    end
    messages[#messages + 1] = message("assistant", vim.json.encode(answer))
    messages[#messages + 1] = message("user", why .. "\nTry again.")
  end
  return nil
end

--- `var v = std.ArrayList(T).init(a);` where the type no longer keeps an allocator: the function with
--- `v` made `.empty` and the allocator passed to each call whose std signature takes one.
function Suggester:unmanaged(lines, check, err)
  -- std.AutoArrayHashMap is gone: under its new name the type is the unmanaged one, rewritten as below.
  local gone = migrations.re_find(MANAGED_GONE, err.message)
  if gone then
    local kind = gone[3][1]
    local renamed = vim.list_slice(lines, 1, #lines)
    renamed[err.line] = migrations.replace(renamed[err.line], "std." .. kind .. "ArrayHashMap(", "std.array_hash_map." .. kind .. "(")
    return self:unmanaged_type(renamed, check, err, "array_hash_map.Custom", lines) -- Auto and String return a Custom
  end
  if not util.ends_with(err.message, "has no member named 'init'") then return nil end
  local t = migrations.re_find(INIT_TYPE, err.message)
  if not t then return nil end
  return self:unmanaged_type(lines, check, err, t[3][1], lines)
end

--- [lines] with [type]'s variable on [err]'s line made unmanaged; [original] is the text before any renaming.
function Suggester:unmanaged_type(lines, check, err, type, original)
  if not self.std then return nil end
  local ok, members = pcall(self.std.members, self.std, type)
  if not ok or not members then return nil end
  local fn = functions.at(lines, err.line)
  if not fn or fn.start >= err.line then return nil end
  local replacement = migrations.unmanaged(lines, fn, err.line, members)
  if not replacement then return nil end
  local new_lines = util.lines(replacement)
  local fixed = table.concat(splice(lines, fn.start, fn.stop, new_lines), "\n")
  if not zigc.is_function_fixed(check, self:check(fixed), fn.start, fn.stop, fn.start + #new_lines - 1) then return nil end
  local text = util.join(original, fn.start, fn.stop)
  local pattern = fixes.pattern(err.message, text)
  if self.store and self.store:is_rejected(pattern.key, pattern:template(replacement)) then return nil end
  return { line = fn.start, original = text, replacement = replacement, reason = M.UNMANAGED, error = err.message,
    offset = err.line - fn.start }
end

--- A format method with the signature from before 0.15, which any error inside it may come from.
function Suggester:format_method(lines, check, err)
  local fn = functions.at(lines, err.line)
  if not fn then return nil end
  local replacement = migrations.format_method(fn)
  if not replacement then return nil end
  local new_lines = util.lines(replacement)
  local fixed = table.concat(splice(lines, fn.start, fn.stop, new_lines), "\n")
  if not zigc.is_function_fixed(check, self:check(fixed), fn.start, fn.stop, fn.start + #new_lines - 1) then return nil end
  local pattern = fixes.pattern(err.message, fn.text)
  if self.store and self.store:is_rejected(pattern.key, pattern:template(replacement)) then return nil end
  return { line = fn.start, original = fn.text, replacement = replacement, reason = M.FORMAT_METHOD, error = err.message,
    offset = err.line - fn.start }
end

--- The error an unused parameter on [line] (a function's first line) hides: with the parameter
--- discarded, zig gets on to checking the body. Nil if nothing else is wrong there.
function Suggester:hidden_behind_unused(lines, line)
  local header = lines[line]
  if not util.ends_with(util.trim_end(header), "{") then return nil end
  local open = header:find("(", 1, true)
  if not open then return nil end
  local close = migrations.matching(header, open)
  if not close then return nil end
  local names = {}
  for _, a in ipairs(migrations.split_args(header:sub(open + 1, close - 1))) do
    local m = migrations.re_find(PARAM_NAME, a)
    if m then names[#names + 1] = m[3][1] end
  end
  local indent = lines[line + 1] and util.indent_of(lines[line + 1]) or ""
  if indent == "" then indent = "    " end
  for _, name in ipairs(names) do
    local probe = slice(lines, 1, line)
    probe[#probe + 1] = indent .. "_ = " .. name .. ";"
    vim.list_extend(probe, slice(lines, line + 1, #lines))
    local result = self:check(table.concat(probe, "\n"))
    -- That was the unused one if its error went away without a "pointless discard" in its place.
    if not util.any(result.errors, function(e) return e.line == line or e.line == line + 1 end) then
      for _, e in ipairs(result.errors) do
        if e.line > line + 1 then
          local hidden = vim.deepcopy(e)
          hidden.line = e.line - 1
          return hidden
        end
      end
      return nil
    end
  end
  return nil
end

return M
