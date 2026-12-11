-- A test suggested for a goal: goal help needs a test to aim at, and writing the first one is the hard
-- part. From the goal, the function's header, and the places the function is called (how it is used
-- says what it gets), the model writes a test with a few examples; zig compiles it against the
-- function's real signature (its body stubbed, as it isn't written yet) before it is offered, and the
-- learner checks the expected values, which are what the steps will aim for.
local util = require("zig-did-you-mean.util")
local regex = require("zig-did-you-mean.regex")

local M = {}

local FUNCTION = regex.new([[^\s*(?:pub\s+)?(?:inline\s+)?fn\s]])
local TEST_NAME = regex.new([[^\s*test\s+"((?:\\.|[^"\\])*)"\s*\{]])

--- Rounds the model gets: each one after the first is told what zig said of the last test.
M.ROUNDS = 3
--- At most this many places the function is called, with a few lines around each.
M.SITES = 4
M.AROUND = 3

--- The function holding [goal]: the line of its header and of its closing brace.
function M.function_range(lines, goal)
  local start
  for k = goal.line, 1, -1 do
    if FUNCTION:test(lines[k]) then
      start = k
      break
    end
  end
  if not start then return nil end
  local stop = require("zig-did-you-mean.functions").body_end(lines, start)
  if not stop then return nil end
  return start, stop
end

--- The parameter names of a function [header] (`fn f(a: u8, comptime T: type) ...`).
function M.parameters(header)
  local open = header:find("(", 1, true)
  if not open then return {} end
  local depth, current, parts = 0, {}, {}
  for i = open + 1, #header do
    local ch = header:sub(i, i)
    if ch == "(" or ch == "[" or ch == "{" then
      depth = depth + 1
    elseif ch == ")" or ch == "]" or ch == "}" then
      if depth == 0 then break end
      depth = depth - 1
    end
    if ch == "," and depth == 0 then
      parts[#parts + 1] = table.concat(current)
      current = {}
    else
      current[#current + 1] = ch
    end
  end
  parts[#parts + 1] = table.concat(current)
  local names = {}
  for _, p in ipairs(parts) do
    local name = util.trim(p):gsub("^comptime%s+", ""):gsub("^noalias%s+", ""):match("^([%a_][%w_]*)%s*:")
    if name and name ~= "_" then names[#names + 1] = name end
  end
  return names
end

--- [lines] with the body of the function from line [start] to [stop] replaced by a stub that compiles
--- whatever it returns, so a test of it can be compiled before the function is written.
function M.stubbed(lines, start, stop)
  local out = vim.list_slice(lines, 1, start - 1)
  -- The header may go on over more lines: up to the one that opens the body.
  local open = start
  for k = start, stop do
    if lines[k]:find("{%s*$") then
      open = k
      break
    end
  end
  vim.list_extend(out, vim.list_slice(lines, start, open))
  local indent = util.indent_of(lines[start])
  for _, p in ipairs(M.parameters(table.concat(vim.list_slice(lines, start, open), " "))) do
    out[#out + 1] = indent .. "    _ = " .. p .. ";"
  end
  out[#out + 1] = indent .. '    @panic("zig-did-you-mean: not written yet");'
  out[#out + 1] = indent .. "}"
  vim.list_extend(out, vim.list_slice(lines, stop + 1, #lines))
  return out
end

--- The places [name] is called: in [lines] (the file, outside [skip_from]..[skip_to], the function
--- itself), and at [refs] ({ file, line } from ZLS, in other files), each with a few lines around it.
function M.call_sites(name, lines, skip_from, skip_to, refs, this_file)
  local sites = {}
  local call = "%f[%w_]" .. util.pesc(name) .. "%s*%("
  local function around(src, line, label)
    local from, to = math.max(1, line - M.AROUND), math.min(#src, line + 1)
    sites[#sites + 1] = label .. ":\n" .. table.concat(vim.list_slice(src, from, to), "\n")
  end
  for i, l in ipairs(lines) do
    if #sites >= M.SITES then break end
    if (i < skip_from or i > skip_to) and l:find(call) and not l:match("^%s*//") then
      around(lines, i, "In this file, line " .. i)
    end
  end
  for _, r in ipairs(refs or {}) do
    if #sites >= M.SITES then break end
    if r.file ~= this_file then
      local text = util.read_file(r.file)
      if text then around(util.lines(text), r.line, "In " .. vim.fs.basename(r.file) .. ", line " .. r.line) end
    end
  end
  return sites
end

M.SYSTEM = table.concat({
  "Someone is learning Zig VERSION. They wrote a goal as a `// goal:` comment in a function they haven't",
  "written yet. Write the test that says what the function should do: two or three checks with concrete",
  "values, each one an example of the goal, calling the function exactly as its header declares it.",
  "Where the function is called in their code, use values like the ones it gets there.",
  "Use std.testing.expectEqual for numbers, bools, enums and optionals (the expected value first, with",
  "@as(T, ...) when it is a literal), std.testing.expectEqualStrings for strings, and",
  "std.testing.expectEqualSlices for other slices; `try` each one. If the function returns an error",
  "union, call it with `try`. If it takes an allocator, pass std.testing.allocator and free what it",
  "returns with defer. Write only the test block, starting with `test \"`, using `std.` for the standard",
  "library. Use Zig VERSION's standard library as it is now. String literals already end in a 0 byte, so",
  '"prog" is a [:0]const u8 as it is; a slice of them is &[_][:0]const u8{ "prog", "a" }.',
  'Answer as JSON: {"code": "the whole test block", "examples": "each example in plain words, one per line"}.',
}, "\n")

M.SCHEMA = {
  type = "object",
  properties = { code = { type = "string" }, examples = { type = "string" } },
  required = { "code", "examples" },
}

--- Inside async.run: a test for [goal] that zig compiles against the function's header: { code, name,
--- examples }, or nil and why not. [ctx] is { ollama, zig, version }; [sites] from call_sites.
function M.suggest(goal, lines, ctx, sites)
  local start, stop = M.function_range(lines, goal)
  if not start then return nil, "the goal isn't inside a function." end
  if goal.name == "main" then
    return nil, "a test can't call `main`, which gets its arguments from the system. Put the goal in a function "
      .. "that `main` calls with what it needs, such as the arguments, and ask on that goal: the call shows the "
      .. "test what the function gets."
  end
  local stub = M.stubbed(lines, start, stop)
  local has_std = util.any(lines, function(l) return l:match("^%s*const%s+std%s*=%s*@import%(\"std\"%)") ~= nil end)
  local header = table.concat(vim.list_slice(lines, start, start), "\n")
  local prompt = { "The goal: " .. goal.text, "", "The function:", "```zig", header, "    // goal: " .. goal.text, "}", "```" }
  if #sites > 0 then
    vim.list_extend(prompt, { "", "Where it is called:" })
    for _, s in ipairs(sites) do
      vim.list_extend(prompt, { "```zig", s, "```" })
    end
  end
  local messages = {
    { role = "system", content = (M.SYSTEM:gsub("VERSION", ctx.version)) },
    { role = "user", content = table.concat(prompt, "\n") },
  }
  local last_err
  for round = 1, M.ROUNDS do
    local ok, answer = pcall(ctx.ollama.chat, ctx.ollama, messages, M.SCHEMA, round == 1 and 0.0 or 0.3, 1500)
    if not ok then return nil, tostring(answer) end
    local decoded = type(answer) == "string" and select(2, pcall(vim.json.decode, answer)) or answer
    local code = type(decoded) == "table" and type(decoded.code) == "string" and util.trim(decoded.code) or nil
    local g
    if code then
      local _, _, found = TEST_NAME:find(code:match("^[^\n]*") or "")
      g = found
    end
    if code and g then
      local source = vim.deepcopy(stub)
      if not has_std then table.insert(source, 1, 'const std = @import("std");') end
      vim.list_extend(source, { "", code, "" })
      -- Every test block the model wrote is checked, not only the first.
      local names = {}
      for _, l in ipairs(util.lines(code)) do
        local _, _, found = TEST_NAME:find(l)
        if found then names[#names + 1] = found[1] end
      end
      local errors = ctx.zig:compile_test(table.concat(source, "\n"), names)
      if #errors == 0 then
        return { code = code, name = g[1], examples = type(decoded.examples) == "string" and util.trim(decoded.examples) or "",
          needs_std = not has_std }
      end
      local said = table.concat(util.map(vim.list_slice(errors, 1, 6), function(e)
        return "line " .. e.line .. ": " .. e.message .. (e.hints and #e.hints > 0 and (" (" .. table.concat(e.hints, "; ") .. ")") or "")
      end), "\n")
      last_err = said
      messages[#messages + 1] = { role = "assistant", content = vim.json.encode(decoded) }
      messages[#messages + 1] = { role = "user", content = "zig doesn't compile that test:\n" .. said
        .. "\nWrite the test again so it compiles, with the same examples where they were right." }
    else
      messages[#messages + 1] = { role = "user", content = "The code must be one test block starting with `test \"`. Write it again." }
    end
  end
  return nil, last_err and ("zig didn't compile the tests the model wrote:\n" .. last_err) or "the model didn't write a test"
end

--- Where the test goes: after the function's closing brace; and the text to insert there.
function M.insertion(lines, goal, test)
  local _, stop = M.function_range(lines, goal)
  return stop, "\n" .. test.code .. "\n"
end

--- What the learner is told once the test is in: each check, as the code says it, to confirm.
function M.message(goal, test)
  local parts = { "**I added a test below `" .. (goal.name or "the function") .. "`.** Check what it expects: it says "
    .. "what the function should do, and the steps will aim for it.", "" }
  local checks = 0
  for _, l in ipairs(util.lines(test.code)) do
    if l:find("std%.testing%.expect") then
      checks = checks + 1
      parts[#parts + 1] = "- `" .. util.trim(l) .. "`"
    end
  end
  if checks == 0 and test.examples ~= "" then
    for _, l in ipairs(util.lines(test.examples)) do
      if not util.is_blank(l) then parts[#parts + 1] = "- " .. util.trim((l:gsub("^%s*[-*]%s*", ""))) end
    end
  end
  parts[#parts + 1] = ""
  parts[#parts + 1] = "*Change any example that isn't what you meant, then use the code action on the goal for the first step.*"
  return table.concat(parts, "\n")
end

return M
