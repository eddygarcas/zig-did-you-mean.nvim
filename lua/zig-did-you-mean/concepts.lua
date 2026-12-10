-- The Zig ideas the learning mode explains, read from data/learning/concepts.md (see its header for
-- how an idea is matched): `hint` asks, `explain` tells, `example` shows; `ruby` is the habit it
-- replaces, `docs` an anchor of the Zig language reference.
local util = require("zig-did-you-mean.util")
local regex = require("zig-did-you-mean.regex")
local functions = require("zig-did-you-mean.functions")

local M = {}

local function trim(s)
  return util.trim(s)
end

--- The ideas in [text], in order. An idea needs a title, a hint, an explanation and a pattern.
function M.parse(text)
  text = text:gsub("\r\n", "\n")
  local sections = {}
  -- Split at lines starting with "## " (the first part, before any, is the header).
  local starts = {}
  local pos = 1
  if text:sub(1, 3) == "## " then starts[#starts + 1] = 1 end
  while true do
    local a = text:find("\n## ", pos, true)
    if not a then break end
    starts[#starts + 1] = a + 1
    pos = a + 1
  end
  for n, s in ipairs(starts) do
    local stop = starts[n + 1] and starts[n + 1] - 1 or #text
    sections[#sections + 1] = text:sub(s + 3, stop)
  end
  local out = {}
  for _, section in ipairs(sections) do
    local nl = section:find("\n", 1, true) or (#section + 1)
    local id = trim(section:sub(1, nl - 1))
    local body = section:sub(nl + 1)
    local example = ""
    local fields_text = body
    local at = body:find("\nexample:\n", 1, true)
    if at then
      example = util.trim_end(body:sub(at + #"\nexample:\n"))
      fields_text = body:sub(1, at - 1)
    elseif body:sub(1, 9) == "example:\n" then
      example = util.trim_end(body:sub(10))
      fields_text = ""
    end
    local fields = {}
    for _, line in ipairs(util.lines(fields_text)) do
      local colon = line:find(":", 1, true)
      if colon and line:sub(1, 1) ~= "#" then
        local key = trim(line:sub(1, colon - 1))
        fields[key] = trim(line:sub(colon + 1))
      end
    end
    local function re(key)
      return fields[key] and regex.new(fields[key]) or nil
    end
    local c = {
      id = id,
      error = re("error"),
      code = re("code"),
      ["function"] = re("function"),
      title = fields.title or "",
      ruby = fields.ruby or "",
      hint = fields.hint or "",
      explain = fields.explain or "",
      docs = fields.docs,
      example = example,
    }
    if (c.error or c.code) and c.title ~= "" and c.hint ~= "" and c.explain ~= "" then out[#out + 1] = c end
  end
  return out
end

local all
--- Every idea of the bundled catalogue.
function M.all()
  if not all then all = M.parse(assert(util.read_file(util.root() .. "/data/learning/concepts.md"))) end
  return all
end

function M.by_id(id)
  for _, c in ipairs(M.all()) do
    if c.id == id then return c end
  end
  return nil
end

--- The idea behind [err] ({ line, message }), or nil: the first whose patterns match its message and the
--- code. That is the error's line, or for an unused parameter its whole function, where whatever should
--- use it is; for a syntax error the line before too (`} elsif (x) {` fails at its body).
function M.find(err, lines, concepts)
  concepts = concepts or M.all()
  local line = lines[err.line]
  if not line then return nil end
  local code
  if err.message == "unused function parameter" then
    local f = functions.at(lines, err.line)
    code = f and f.text or line
  elseif util.starts_with(err.message, "expected ") then
    local parts = {}
    for _, l in ipairs({ lines[err.line - 1], line }) do
      parts[#parts + 1] = (util.split_comment(l))
    end
    code = table.concat(parts, "\n")
  else
    code = (util.split_comment(line))
  end
  local fn_text
  local function function_text()
    if not fn_text then
      local f = functions.at(lines, err.line)
      fn_text = f and f.text or line
    end
    return fn_text
  end
  for _, c in ipairs(concepts) do
    if (not c.error or c.error:test(err.message)) and (not c.code or c.code:test(code))
      and (not c["function"] or c["function"]:test(function_text())) then
      return c
    end
  end
  return nil
end

--- An unused parameter is only a symptom: the model tends to answer with the idea of unused names.
function M.can_pick(err)
  return err.message ~= "unused function parameter"
end

local NONE = "none"
M.PICK_SYSTEM = table.concat({
  "You help someone who knows Ruby and is learning Zig. Given a Zig compile error and the code, pick the",
  "one idea from the list that explains this exact mistake, so the learner can be taught it. Answer",
  '"none" if no idea in the list explains it: an idea that doesn\'t fit teaches the learner something',
  'wrong, so when in doubt, answer "none". Names the standard library renamed or removed (an error that',
  'it has no member of that name) aren\'t in the list: answer "none" for those. Answer as JSON:',
  '{"idea": "<id or none>"}.',
}, "\n")
M.FITS_SYSTEM = table.concat({
  "Someone learning Zig made the mistake below. Would doing what the explanation says fix this exact",
  "error on the marked line? Answer true only if the explanation is about this mistake and following it",
  "fixes it; answer false if it is about something else, or only partly related. Answer as JSON:",
  '{"fits": true or false}.',
}, "\n")

--- The idea a model picks for [err] when no pattern found one (only an id from the catalogue), and only
--- if a second, narrower question agrees that following it fixes this exact error. Runs inside
--- async.run; nil for none. A wrong idea teaches something wrong, so the model is told to answer none
--- when in doubt.
function M.pick(err, lines, ollama, concepts)
  if not M.can_pick(err) then return nil end
  concepts = concepts or M.all()
  local ideas, seen = {}, {}
  for _, c in ipairs(concepts) do
    if not seen[c.title] then
      seen[c.title] = true
      ideas[#ideas + 1] = c
    end
  end
  local list = util.map(ideas, function(c)
    return "- " .. c.id .. ": " .. c.title .. ". " .. c.explain:sub(1, 140)
  end)
  local ids = util.map(ideas, function(c) return c.id end)
  ids[#ids + 1] = NONE
  local messages = {
    { role = "system", content = M.PICK_SYSTEM },
    { role = "user", content = "Compiler error:\n" .. table.concat(vim.list_extend({ err.message }, err.hints or {}), "\n")
      .. "\n\nCode (the line with the error is marked >>):\n" .. util.excerpt(lines, err.line)
      .. "\n\nIdeas:\n" .. table.concat(list, "\n") },
  }
  local schema = {
    type = "object",
    properties = { idea = { type = "string", enum = ids } },
    required = { "idea" },
  }
  local answer = ollama:chat(messages, schema, 0.0, 40)
  local ok, decoded = pcall(vim.json.decode, answer)
  local id = ok and type(decoded) == "table" and decoded.idea or nil
  local chosen
  for _, c in ipairs(ideas) do
    if c.id == id then chosen = c end
  end
  if not chosen then return nil end
  local fits_messages = {
    { role = "system", content = M.FITS_SYSTEM },
    { role = "user", content = "Compiler error:\n" .. err.message .. "\n\nCode (the line with the error is marked >>):\n"
      .. util.excerpt(lines, err.line) .. "\n\nExplanation:\n" .. chosen.title .. ". " .. chosen.explain },
  }
  local fits_schema = { type = "object", properties = { fits = { type = "boolean" } }, required = { "fits" } }
  local fits = ollama:chat(fits_messages, fits_schema, 0.0, 20)
  local ok2, d2 = pcall(vim.json.decode, fits)
  if ok2 and type(d2) == "table" and d2.fits == true then return chosen end
  return nil
end

return M
