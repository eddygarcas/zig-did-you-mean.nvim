-- Finishing the line being typed. When typing stops on an unfinished call or assignment, such as
-- `intern = @splat(` after `var intern: [100]u8 = undefined;`, the ways to finish it are worked out:
-- from what a builtin needs and the types the file declares (one u8 for every element of `intern`), and
-- from the hints model. Only ways zig accepts, checked with the rest of the file, are offered: first in
-- completion, and as a hint at the cursor that says what the builtin does, from this Zig's language
-- reference.
local util = require("zig-did-you-mean.util")
local zigc = require("zig-did-you-mean.zig")

local M = {}

--- At most this many ways are checked with zig, and this many offered.
M.MAX_CHECKS = 6
M.MAX_OFFERED = 3

-- Builtins -----------------------------------------------------------------------------------------

--- Builtins that take one value and make the type the result needs (the assignment's type).
local ONE_VALUE = {
  intCast = true, truncate = true, floatFromInt = true, intFromFloat = true, floatCast = true,
  enumFromInt = true, intFromEnum = true, intFromBool = true, bitCast = true, ptrCast = true,
  errorFromInt = true, intFromError = true, alignCast = true, constCast = true,
}

local function unescape(s)
  return (s:gsub("&quot;", '"'):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&#39;", "'"):gsub("&amp;", "&"))
end

local function text_of(html)
  return util.trim((unescape(html:gsub("<[^>]+>", "")):gsub("%s+", " ")))
end

local langrefs = {}

--- What this Zig's language reference says of the builtin @[name]: { signature, about }; nil if the
--- reference isn't installed beside zig or doesn't have it. [lib] is zig's lib folder.
function M.builtin_doc(lib, name)
  if not lib then return nil end
  local html = langrefs[lib]
  if html == nil then
    html = util.read_file(vim.fs.dirname(lib) .. "/doc/langref.html") or false
    langrefs[lib] = html
  end
  if not html then return nil end
  local at = html:find('<h3 id="' .. name .. '">', 1, true)
  if not at then return nil end
  local stop = html:find("<h3 ", at + 1, true) or #html
  local section = html:sub(at, stop)
  local signature = section:match("<pre><code>(.-)</code></pre>")
  local about = section:match("<p>(.-)</p>")
  if not signature then return nil end
  about = about and text_of(about) or nil
  -- The first sentence is enough at the cursor.
  if about then about = about:match("^(.-%.)%s") or about end
  return { signature = text_of(signature), about = about }
end

-- The line -----------------------------------------------------------------------------------------

--- Parentheses opened and not closed in [code], outside strings and characters.
local function open_parens(code)
  local depth, quote, i = 0, nil, 1
  while i <= #code do
    local c = code:sub(i, i)
    if quote then
      if c == "\\" then i = i + 1 elseif c == quote then quote = nil end
    elseif c == '"' or c == "'" then
      quote = c
    elseif c == "/" and code:sub(i + 1, i + 1) == "/" then
      break
    elseif c == "(" then
      depth = depth + 1
    elseif c == ")" then
      depth = depth - 1
    end
    i = i + 1
  end
  return depth
end

--- The innermost call still open in [before]: { name, builtin, args } (args: what is typed inside).
local function open_call(before)
  local depth = 0
  for i = #before, 1, -1 do
    local c = before:sub(i, i)
    if c == ")" then
      depth = depth + 1
    elseif c == "(" then
      if depth == 0 then
        local head = before:sub(1, i - 1)
        local name = head:match("([%w_]+)$")
        if not name then return nil end
        local builtin = head:sub(-#name - 1, -#name - 1) == "@"
        return { name = name, builtin = builtin, args = before:sub(i + 1) }
      end
      depth = depth - 1
    end
  end
  return nil
end

--- Whether the cursor is on an unfinished statement worth finishing: inside a call left open, or right
--- after `=`; and what follows the cursor on the line is only what an editor closes by itself.
function M.unfinished(before, after)
  if not after:match("^[%s%)%];]*$") then return false end
  if before:match("^%s*//") then return false end
  if open_parens(before) > 0 then return true end
  return before:match("[^=!<>]=%s*$") ~= nil
end

--- [line] with its calls closed and the statement ended, as zig fmt would want it.
function M.closed(line)
  local out = util.trim_end(line)
  local n = open_parens(out)
  if n > 0 then out = out .. string.rep(")", n) end
  if not out:match("[;{},]$") then out = out .. ";" end
  return out
end

-- Types --------------------------------------------------------------------------------------------

--- The name [before] assigns to (`intern = ...`, `self.intern = ...`, `var intern: T = ...`) and the type
--- written there, if any.
local function assigned(before)
  local name, typ = before:match("^%s*var%s+([%w_]+)%s*:%s*(.-)%s*=[^=]")
  if not name then name, typ = before:match("^%s*const%s+([%w_]+)%s*:%s*(.-)%s*=[^=]") end
  if name then return name, typ end
  local target = before:match("^%s*([%w_%.]+)%s*=[^=]")
  if not target then return nil end
  return target:match("([%w_]+)$"), nil
end

--- The type [name] is declared with above line [row] of [lines]: a var or const with a type, a
--- parameter, or a struct field. Nearest first.
function M.declared_type(lines, row, name)
  local n = util.pesc(name)
  for i = row - 1, 1, -1 do
    local l = lines[i]:gsub("//.*$", "")
    local t = l:match("%f[%w_]var%s+" .. n .. "%s*:%s*(.-)%s*=")
      or l:match("%f[%w_]const%s+" .. n .. "%s*:%s*(.-)%s*=")
      or l:match("[%(,]%s*" .. n .. "%s*:%s*([^,%)]+)")
      or l:match("^%s*" .. n .. "%s*:%s*([^,=]+),?%s*$")
    if t then return util.trim(t) end
  end
  return nil
end

--- The element type of an array or vector type, or nil.
function M.element_type(typ)
  if not typ then return nil end
  local elem = typ:match("^%[[^%]]*%]%s*(.+)$")
  if elem then return util.trim(elem) end
  elem = typ:match("^@Vector%(%s*[^,]+,%s*(.-)%s*%)$")
  return elem
end

--- Values of type [typ] to try where any value will do.
function M.plain_values(typ)
  if not typ then return {} end
  if typ:sub(1, 1) == "?" then return { "null" } end
  if typ:match("^[iu]%d+$") or typ:match("^[iu]size$") or typ:match("^c_u?%a+$") or typ == "comptime_int" then return { "0" } end
  if typ:match("^f%d+$") or typ == "comptime_float" then return { "0" } end
  if typ == "bool" then return { "false" } end
  return { ".{}" }
end

--- Names declared before line [row] in the function holding it (parameters first), nearest first.
local function names_in_scope(lines, row)
  local f = require("zig-did-you-mean.functions").at(lines, row)
  local first = f and f.start or 1
  local out, seen = {}, {}
  for i = row - 1, first, -1 do
    local l = lines[i]
    for name in l:gmatch("%f[%w_]var%s+([%w_]+)") do
      if not seen[name] then seen[name] = true; out[#out + 1] = name end
    end
    for name in l:gmatch("%f[%w_]const%s+([%w_]+)") do
      if not seen[name] then seen[name] = true; out[#out + 1] = name end
    end
    if i == first then
      for name in l:gmatch("[%(,]%s*([%w_]+)%s*:") do
        if not seen[name] then seen[name] = true; out[#out + 1] = name end
      end
    end
  end
  return out
end

-- Candidates ---------------------------------------------------------------------------------------

--- Ways to finish the call open in [before] that follow from the builtin and the declared types:
--- each { text } is what goes at the cursor (the line is closed after it).
function M.candidates(before, lines, row)
  local call = open_call(before)
  if not call or not call.builtin then return {} end
  if not util.is_blank(call.args) then return {} end
  local name, typ = assigned(before)
  if name and not typ then typ = M.declared_type(lines, row, name) end
  local out = {}
  local function add(text) out[#out + 1] = { text = text, why = call.name } end
  if call.name == "splat" then
    for _, v in ipairs(M.plain_values(M.element_type(typ))) do
      add(v)
    end
  elseif call.name == "memset" then
    -- `@memset(` on its own: fill an array or slice declared above.
    for _, n in ipairs(names_in_scope(lines, row)) do
      local t = M.declared_type(lines, row, n)
      local elem = M.element_type(t)
      if elem then
        add("&" .. n .. ", " .. M.plain_values(elem)[1])
      elseif t and t:match("^%[%]") then
        add(n .. ", " .. M.plain_values(util.trim(t:sub(3)))[1])
      end
    end
  elseif call.name == "as" and typ then
    add(typ .. ", ")
  elseif ONE_VALUE[call.name] then
    for _, n in ipairs(names_in_scope(lines, row)) do
      if n ~= name then add(n) end
    end
  end
  return out
end

--- [before] plus [text], closed, with what was after the cursor dropped (the closing it held is redone).
function M.finished_line(before, text)
  return M.closed(before .. text)
end

-- Checking -----------------------------------------------------------------------------------------

--- Inside async.run: the ways to finish line [row] of [source] (cursor at byte [col], 0-based) that zig
--- accepts: { line, text, why, checked }. [model] (or nil) gives more ways from the hints model:
--- model:fill(prefix, suffix, ...). [stale]() true stops early with nothing.
function M.find(zig, source, row, col, model, stale)
  local lines = util.lines(source)
  local line = lines[row]
  if not line then return {} end
  local before, after = line:sub(1, col), line:sub(col + 1)
  if not M.unfinished(before, after) then return {} end
  local tries, seen = {}, {}
  local function try(text, why)
    local new = M.finished_line(before, text)
    if seen[new] or #tries >= M.MAX_CHECKS then return end
    seen[new] = true
    tries[#tries + 1] = { line = new, text = text, why = why }
  end
  for _, c in ipairs(M.candidates(before, lines, row)) do
    try(c.text, c.why)
  end
  if model then
    local caret = col
    for i = 1, row - 1 do
      caret = caret + #lines[i] + 1
    end
    local prefix = source:sub(math.max(1, caret - 3000 + 1), caret)
    local suffix = source:sub(caret + 1, caret + 1500)
    for _, sample in ipairs({ { 0.0, 0 }, { 0.7, 1 } }) do
      if stale() then return {} end
      local ok, text = pcall(model.fill, model, prefix, suffix, sample[1], sample[2])
      if ok and text and not util.is_blank(text) then
        -- What the model wrote up to the end of the statement; the line is closed after it.
        text = text:gsub("%s*$", "")
        local closing = after:match("^[%)%];%s]*")
        if closing ~= "" and util.ends_with(text, closing) then text = text:sub(1, -#closing - 1) end
        try(text, nil)
      end
    end
  end
  if #tries == 0 or stale() then return {} end
  -- What zig says of the file without this line: errors elsewhere were there already.
  local blank = vim.deepcopy(lines)
  blank[row] = ""
  local base = zig:check(table.concat(blank, "\n"))
  if stale() then return {} end
  local found = {}
  for _, t in ipairs(tries) do
    local fixed = vim.deepcopy(lines)
    fixed[row] = t.line
    local text = table.concat(fixed, "\n")
    local after_check = zig:check(text)
    if stale() then return {} end
    local on_line = util.any(after_check.errors, function(e) return e.line == row end)
    if not on_line and after_check.stage >= zigc.Stage.TYPES and zigc.keeps_working(base, after_check) then
      -- Zig skips functions nothing calls: then it didn't look at this line at all.
      t.checked = zig:analyses(text, row)
      if stale() then return {} end
      -- A way only the model thought of is offered only if zig really checked it.
      if t.checked or t.why then found[#found + 1] = t end
      if #found >= M.MAX_OFFERED then break end
    end
  end
  return found
end

--- How the first way is put at the cursor: what to write, and what the builtin does.
function M.message(found, lib)
  local first = found[1]
  local parts = { "Finish it: " .. util.trim(first.line) }
  local doc = first.why and M.builtin_doc(lib, first.why) or nil
  if doc then
    parts[#parts + 1] = doc.signature .. (doc.about and (": " .. doc.about) or "")
  end
  if not first.checked then
    parts[#parts + 1] = "(Nothing calls this function yet, so zig hasn't checked this line.)"
  end
  if #found > 1 then
    parts[#parts + 1] = "Or: " .. table.concat(util.map(vim.list_slice(found, 2), function(f) return util.trim(f.line) end), "  ")
  end
  return table.concat(parts, "\n")
end

return M
