-- Finishing the line being typed. When typing stops on an unfinished call or assignment, such as
-- `intern = @splat(` after `var intern: [100]u8 = undefined;`, the ways to finish it are worked out:
-- from what a builtin needs and the types the file declares (one u8 for every element of `intern`), and
-- from the hints model. Only ways zig accepts, checked with the rest of the file, are offered: first in
-- completion, and as a hint at the cursor that says what the builtin does, from this Zig's language
-- reference.
local util = require("zig-did-you-mean.util")
local zigc = require("zig-did-you-mean.zig")
local async = require("zig-did-you-mean.async")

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
        return { name = name, builtin = builtin, args = before:sub(i + 1), callee = head:match("([%w_%.]+)$") }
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
  local elem = typ:match("^%[[^%]]+%]%s*(.+)$")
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
  -- A struct (a capitalised name, maybe namespaced) may take its defaults.
  if typ:match("^%u[%w_]*$") or typ:match("%.%u[%w_]*$") then return { ".{}" } end
  return {}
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
      -- An element with no plain value (a string, a slice) can't be filled this way: the name is passed over.
      local value = elem and M.plain_values(elem)[1]
      local slice_value = not elem and t and t:match("^%[%]") and M.plain_values(util.trim(t:sub(3)))[1]
      if value then
        add("&" .. n .. ", " .. value)
      elseif slice_value then
        add(n .. ", " .. slice_value)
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

-- What ZLS says ------------------------------------------------------------------------------------

--- How a value of type [have], named [name], is passed where [want] is expected: [name], `&name`, or nil
--- if it doesn't fit (zig has the last word: this only picks what is worth trying).
function M.fit(name, have, want)
  if not have or not want then return nil end
  have, want = util.trim(have), util.trim(want)
  if have == want then return name end
  -- `std.mem.Allocator` and `Allocator` are the same type, named from two places.
  local function last(t) return t:match("^[%w_%.]+$") and t:match("([%w_]+)$") or t end
  if last(have) == last(want) and have:match("^[%w_%.]+$") and want:match("^[%w_%.]+$") then return name end
  local opt = want:match("^%?(.+)$")
  if opt then return M.fit(name, have, opt) end
  local konst, elem = want:match("^%[%](const%s+)(.+)$")
  if not elem then elem = want:match("^%[%](.+)$") end
  if elem then
    -- A slice: from an array (`&a`), a pointer to one, or a slice of the same elements.
    local arr = have:match("^%[[^%]]+%]%s*(.+)$")
    if arr == elem then return "&" .. name end
    local parr = have:match("^%*const%s+%[[^%]]*%]%s*(.+)$") or have:match("^%*%[[^%]]*%]%s*(.+)$")
    if parr == elem and (konst or not have:match("^%*const")) then return name end
    local hc, he = have:match("^%[%](const%s+)(.+)$")
    if not he then he = have:match("^%[%](.+)$") end
    if he == elem and (konst or not hc) then return name end
    return nil
  end
  local pointee = want:match("^%*const%s+(.+)$") or want:match("^%*(.+)$")
  if pointee and util.trim(pointee) == have then return "&" .. name end
  return nil
end

--- Element types worth trying for a `comptime T: type` parameter: those of the arrays and slices in
--- scope, in their order.
local function element_types(names)
  local out, seen = {}, {}
  for _, n in ipairs(names) do
    local e = M.element_type(n.type) or n.type:match("^%[%]const%s+(.+)$") or n.type:match("^%[%](.+)$")
      or n.type:match("^%*const%s+%[[^%]]*%](.+)$")
    if e and not seen[e] and e:match("^[%w_%.]+$") then
      seen[e] = true
      out[#out + 1] = e
    end
  end
  return out
end

--- How much [name] looks like the parameter [param]: the same name, one starting with the other, or
--- the same first letter (`width` for `w`).
local function likeness(name, param)
  if not param then return 0 end
  local b = param:lower()
  local best = 0
  -- Any part of a path counts: `init.arena.allocator()` is like `arena`.
  for part in name:lower():gmatch("[%w_]+") do
    local score = 0
    if part == b then
      score = 3
    elseif util.starts_with(part, b) or util.starts_with(b, part) then
      score = 2
    elseif part:sub(1, 1) == b:sub(1, 1) then
      score = 1
    end
    best = math.max(best, score)
  end
  return best
end

--- The ways to fill parameter [p] (its type already worked out): expressions, best first. Names already
--- passed ([used]) come after the others.
local function choices_for(p, names, target, used)
  used = used or {}
  local typ = p.type
  if not typ then return {} end
  if typ == "type" then return element_types(names) end
  if typ == "anytype" then return {} end
  local out, seen = {}, {}
  local function add(e) if e and not seen[e] then seen[e] = true; out[#out + 1] = e end end
  local ranked = {}
  for i, n in ipairs(names) do
    if n.name ~= target then
      -- A name ending in the type's own name (`allocator()` for an `Allocator`) is what it is for.
      local last = n.name:gsub("%(%)$", ""):match("([%w_]+)$") or n.name
      local own = typ:match("([%w_]+)$")
      local bonus = (own and last:lower() == own:lower()) and 2 or 0
      ranked[#ranked + 1] = { n = n, i = i, score = likeness(n.name, p.name) + bonus - (used[n.name] and 10 or 0) }
    end
  end
  table.sort(ranked, function(x, y)
    if x.score ~= y.score then return x.score > y.score end
    return x.i < y.i
  end)
  for _, r in ipairs(ranked) do
    add(M.fit(r.n.name, r.n.type, typ))
  end
  for _, v in ipairs(M.plain_values(typ)) do
    if v ~= ".{}" or #out == 0 then add(v) end
  end
  return out
end

--- Whether values of type [t] are plain (numbers, slices, optionals, functions, types): nothing to
--- look inside for an argument.
local function plain(t)
  return t == nil or t:match("^[iuf]%d+$") or t:match("^[iu]size$") or t == "bool" or t == "type" or t == "void"
    or t:match("^comptime_") or t:match("^[%[%?]") or t:match("^fn[%s%(]") or t:match("^%*?const %[") or t == "anytype"
end

--- [names] plus what is inside them, when a parameter of [sig] from the cursor on has nothing in [names]
--- that fits: the fields of each value in scope (`init.gpa`), and the methods without arguments of those
--- values and fields (`init.arena.allocator()`). [members](expr) gives { name, type, kind } (ZLS).
M.EXPAND_ROOTS = 4
function M.expand(names, sig, members, target)
  local wanted = {}
  for i = sig.active, #sig.params do
    local t = sig.params[i].type
    if t and t ~= "type" and t ~= "anytype" and not t:match("%f[%w_]%u%f[^%w_]") then
      local fits = util.any(names, function(n) return n.name ~= target and M.fit(n.name, n.type, t) ~= nil end)
      if not fits then wanted[#wanted + 1] = t end
    end
  end
  if #wanted == 0 then return names end
  local out = vim.deepcopy(names)
  local function fits_wanted(t)
    return util.any(wanted, function(w) return M.fit("x", t, w) ~= nil end)
  end
  local function inside(expr, depth)
    local fields = {}
    for _, m in ipairs(members(expr)) do
      if m.kind == 5 then
        local name = expr .. "." .. m.name
        out[#out + 1] = { name = name, type = m.type }
        if not plain(m.type) then fields[#fields + 1] = name end
      else
        -- A method taking only the value itself: `fn (arena: *ArenaAllocator) Allocator`.
        local params, result = m.type:match("^fn%s*%(([^%)]*)%)%s*(.+)$")
        if params and not params:find(",", 1, true) and result and fits_wanted(result) then
          out[#out + 1] = { name = expr .. "." .. m.name .. "()", type = util.trim(result) }
        end
      end
    end
    if depth < 2 then
      for i = 1, math.min(#fields, M.EXPAND_ROOTS) do
        inside(fields[i], depth + 1)
      end
    end
  end
  local roots = 0
  for _, n in ipairs(names) do
    if roots >= M.EXPAND_ROOTS then break end
    if n.name ~= target and not plain(n.type) then
      roots = roots + 1
      inside(n.name, 1)
    end
  end
  return out
end

--- Ways to finish the call open at the cursor from its signature (ZLS): the parameters from the one at
--- the cursor on, each filled with a name in scope whose type fits or a plain value of its type; a
--- `comptime T: type` takes an element type in scope, and the later parameters' T becomes it.
--- [typed] is what is typed of the current argument. Each way is { text, uses = { name } }.
function M.from_signature(sig, names, target, typed)
  local params = sig.params
  local first = sig.active
  if first < 1 or first > #params then return {} end
  local function build(pick)
    local args, uses, subst, used = {}, {}, {}, {}
    for i = first, #params do
      local p = vim.deepcopy(params[i])
      for from, to in pairs(subst) do
        p.type = p.type and p.type:gsub("%f[%w_]" .. util.pesc(from) .. "%f[^%w_]", to) or nil
      end
      local choices = choices_for(p, names, target, used)
      if i == first and typed ~= "" then
        choices = util.filter(choices, function(c) return util.starts_with(c:gsub("^&", ""), typed) end)
      end
      local c = choices[pick[i] or 1]
      if not c then return nil end
      if p.type == "type" then subst[p.name] = c end
      args[#args + 1] = c
      local name = c:match("^&?([%a_][%w_%.]*%(?%)?)")
      if name then uses[#uses + 1] = name; used[name] = true end
    end
    return { text = table.concat(args, ", "), uses = uses }
  end
  local out, seen = {}, {}
  local function add(w) if w and not seen[w.text] then seen[w.text] = true; out[#out + 1] = w end end
  add(build({}))
  -- Then the second and third choice for each parameter, the others left at their first.
  for i = first, #params do
    for k = 2, 3 do
      add(build({ [i] = k }))
    end
  end
  return out
end

-- Checking -----------------------------------------------------------------------------------------

-- Errors on the line being typed that are about the statement, not about how its call is finished.
local STATEMENT = { "ignored", "unused local", "never mutated" }

-- What zig said of a file without the line being typed, by zig, line and text: the last few.
local memo, memo_order = {}, {}
local MEMO_SIZE = 8

local function remembered(key)
  return memo[key]
end

local function remember(key, value)
  if not memo[key] then
    memo_order[#memo_order + 1] = key
    if #memo_order > MEMO_SIZE then memo[table.remove(memo_order, 1)] = nil end
  end
  memo[key] = value
end

--- The line a name is declared on, at or above [row], or nil.
local function declared_on(lines, row, name)
  local n = util.pesc(name)
  for i = row, 1, -1 do
    local l = lines[i]:gsub("//.*$", "")
    if l:match("%f[%w_]var%s+" .. n .. "%f[^%w_]") or l:match("%f[%w_]const%s+" .. n .. "%f[^%w_]")
      or l:match("[%(,]%s*" .. n .. "%s*:") then
      return i
    end
  end
  return nil
end

--- Inside async.run: the ways to finish line [row] of [source] (cursor at byte [col], 0-based) that zig
--- accepts: { line, text, why, doc, uses, checked }. [ask](row, col) gives what ZLS says there (or nil);
--- [model] (or nil) gives more ways from the hints model: model:fill(prefix, suffix, ...). [stale]()
--- true stops early with nothing.
function M.find(zig, source, row, col, model, stale, ask)
  local lines = util.lines(source)
  local line = lines[row]
  if not line then return {} end
  local before, after = line:sub(1, col), line:sub(col + 1)
  if not M.unfinished(before, after) then return {} end
  local call = open_call(before)
  local target, target_type = assigned(before)
  local info = ask and ask(row, col) or nil
  if stale() then return {} end
  local names = info and info.names or {}
  if target and not target_type and info then
    local at = before:find("%f[%w_]" .. util.pesc(target) .. "%f[^%w_]")
    if at then target_type = info.typeof(row, at) end
  end
  if target and not target_type then target_type = M.declared_type(lines, row, target) end
  local types = {}
  for _, n in ipairs(names) do
    types[n.name] = n.type
  end
  local sig = info and info.signature
  local doc
  if sig then
    local about = sig.doc and util.trim((sig.doc:gsub("%s+", " "))) or nil
    doc = { signature = sig.label, about = about and (about:match("^(.-%.)%s") or about) or nil }
  elseif call and call.builtin then
    doc = M.builtin_doc(zig.lib_dir and zig:lib_dir() or nil, call.name)
  end
  local tries, seen = {}, {}
  local function try(text, uses, from_model)
    local new = M.finished_line(before, text)
    if seen[new] or #tries >= M.MAX_CHECKS then return end
    seen[new] = true
    tries[#tries + 1] = { line = new, text = text, why = (not from_model) and (call and call.name or "=") or nil,
      uses = uses or {}, doc = doc }
  end
  -- What the builtin needs, from the type the result goes to.
  for _, c in ipairs(M.candidates(before, lines, row)) do
    try(c.text, { c.text:match("^&?([%a_][%w_]*)") })
  end
  local typed = before:match("[%w_]*$")
  if sig and call then
    -- The argument at the cursor, by the commas typed in this call (outside nested calls and strings).
    local depth, commas, quote = 0, 0, nil
    for ch in call.args:gmatch(".") do
      if quote then
        if ch == quote then quote = nil end
      elseif ch == '"' or ch == "'" then
        quote = ch
      elseif ch == "(" or ch == "[" or ch == "{" then
        depth = depth + 1
      elseif ch == ")" or ch == "]" or ch == "}" then
        depth = depth - 1
      elseif ch == "," and depth == 0 then
        commas = commas + 1
      end
    end
    sig = vim.tbl_extend("force", sig, { active = commas + 1 })
    -- A method called on a value (`args.toSlice(`): its first parameter is that value.
    local root = call.callee and call.callee:match("^([%w_]+)%.")
    if root and types[root] and types[root] ~= "type" and #sig.params > 0 then
      sig = vim.tbl_extend("force", sig, { params = vim.list_slice(sig.params, 2) })
    end
    -- Nothing in scope fits a parameter: look inside the values in scope (`init.gpa`,
    -- `init.arena.allocator()`).
    if info and info.members then
      names = M.expand(names, sig, info.members, target)
      for _, n in ipairs(names) do
        types[n.name] = types[n.name] or n.type
      end
      if stale() then return {} end
    end
    local base = before:sub(1, #before - #typed)
    for _, w in ipairs(M.from_signature(sig, names, target, typed)) do
      local new = M.closed(base .. w.text)
      if not seen[new] and #tries < M.MAX_CHECKS then
        seen[new] = true
        tries[#tries + 1] = { line = new, text = w.text, why = call.name, uses = w.uses, doc = doc }
      end
    end
  elseif target and not call and target_type then
    -- `x = `: a name in scope of x's type, or a plain value of it.
    for _, c in ipairs(choices_for({ type = target_type }, names, target)) do
      try(c, { c:match("^&?([%a_][%w_]*)$") })
    end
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
        local uses = {}
        for n in text:gmatch("[%a_][%w_]*") do
          if types[n] then uses[#uses + 1] = n end
        end
        try(text, uses, true)
      end
    end
  end
  if #tries == 0 or stale() then return {} end
  -- What zig says of the file without this line (errors elsewhere were there already), whether zig
  -- looks at this function at all, and each way: all at once, as each is a zig of its own. The first
  -- two don't change while the line is typed, so they are kept for the next pause.
  local blank = vim.deepcopy(lines)
  blank[row] = ""
  local blank_text = table.concat(blank, "\n")
  local texts = {}
  for i, t in ipairs(tries) do
    local fixed = vim.deepcopy(lines)
    -- A name declared here isn't used yet, and zig would stop at that before checking the call: it is
    -- used on the same line (so other lines keep their numbers) in what zig checks.
    local kind, declared = t.line:match("^%s*(const)%s+([%w_]+)")
    if not kind then kind, declared = t.line:match("^%s*(var)%s+([%w_]+)") end
    if declared then
      local pattern = "%f[%w_]" .. util.pesc(declared) .. "%f[^%w_]"
      for k, l in ipairs(lines) do
        if k ~= row and l:find(pattern) then declared = nil break end
      end
    end
    fixed[row] = declared and (t.line .. " _ = " .. (kind == "var" and "&" or "") .. declared .. ";") or t.line
    texts[i] = table.concat(fixed, "\n")
  end
  local key = zig.zig .. "\0" .. (zig.file or "") .. "\0" .. row .. "\0" .. blank_text
  local known = remembered(key)
  local jobs = {}
  if not known then
    jobs[#jobs + 1] = function() return zig:check(blank_text) end
    jobs[#jobs + 1] = function() return zig:analyses(texts[1], row) end
  end
  for i = 1, #texts do
    jobs[#jobs + 1] = function() return zig:check(texts[i]) end
  end
  local results = async.all(jobs)
  if stale() then return {} end
  if not known then
    known = { base = table.remove(results, 1), analysed = table.remove(results, 1) }
    remember(key, known)
  end
  local base = known.base
  local found = {}
  for i, t in ipairs(tries) do
    local after_check = results[i]
    -- A value or a name not used yet is zig's complaint about the statement, which is still being
    -- written, not about how the call is finished.
    local function statement(e)
      return e.line == row and util.any(STATEMENT, function(m) return e.message:find(m, 1, true) ~= nil end)
    end
    local on_line = util.any(after_check.errors, function(e) return e.line == row and not statement(e) end)
    t.unused = util.any(after_check.errors, function(e) return e.line == row and e.message:find("ignored", 1, true) ~= nil end)
    local others = vim.tbl_extend("force", after_check, { errors = util.filter(after_check.errors, function(e)
      return not statement(e)
    end) })
    if not on_line and after_check.stage >= zigc.Stage.TYPES and zigc.keeps_working(base, others) then
      -- Zig skips functions nothing calls: then it didn't look at this line at all.
      t.checked = known.analysed
      -- A way only the model thought of is offered only if zig really checked it.
      if t.checked or t.why then
        -- Where the values come from: the name assigned to, and the names passed.
        local from, listed = {}, {}
        local function note(n, typ)
          if not n or listed[n] or not typ then return end
          listed[n] = true
          local at = declared_on(lines, row - 1, n:match("^[%w_]+") or n)
          from[#from + 1] = "`" .. n .. "` is `" .. typ .. "`" .. (at and (" (line " .. at .. ")") or "")
        end
        note(target, target_type)
        for _, n in ipairs(t.uses) do
          note(n, types[n] or M.declared_type(lines, row, n))
        end
        t.from = from
        found[#found + 1] = t
      end
      if #found >= M.MAX_OFFERED then break end
    end
  end
  return found
end

--- How the first way is put at the cursor: what to write, what the call does, and where its values
--- come from. [lib] is zig's lib folder (for the language reference when ZLS isn't there).
function M.message(found, lib)
  local first = found[1]
  local parts = { "Finish it: " .. util.trim(first.line) }
  local doc = first.doc or (first.why and M.builtin_doc(lib, first.why)) or nil
  if doc then
    parts[#parts + 1] = doc.signature .. (doc.about and (": " .. doc.about) or "")
  end
  if first.from and #first.from > 0 then
    parts[#parts + 1] = "From: " .. table.concat(first.from, ", ") .. "."
  end
  if first.unused then
    parts[#parts + 1] = "Its value isn't used yet: give it a name (`const x = ...`) or drop it (`_ = ...`)."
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
