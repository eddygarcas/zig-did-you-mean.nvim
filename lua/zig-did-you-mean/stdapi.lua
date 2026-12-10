-- What the standard library really offers, read from the source of the user's own Zig (a port of
-- StdApi.kt). Models remember older APIs; the actual signatures, and how to make the values they take,
-- let them write the current one.
local util = require("zig-did-you-mean.util")
local regex = require("zig-did-you-mean.regex")
local functions = require("zig-did-you-mean.functions")

local M = {}

local MAX_MEMBERS = 24
local MAX_SIGNATURE = 180
local IMPORT = regex.new([[@import\("([^"]+\.zig)"\)((?:\.\w+)*)]])
--- `struct 'array_list.Aligned(t.Row,null)' has no member named 'init'`
local TYPE = regex.new([[(?:struct|union|enum|opaque) '([\w.]+?)(?:\(.*?\))?']])
local NO_MEMBER = regex.new([[has no member named '(\w+)']])
--- Names in a deprecation note: Deprecated; use `SafeAllocator`.
local NAME = regex.new("`(?:std\\.)?([\\w.]+)`")
local USED = regex.new([[\.(\w+)\(]])
--- A hint the compiler module tagged with where in std it points: `[std/Io/Dir.zig:1333]`.
local PLACE = regex.new("\\[std/(\\S+\\.zig):(\\d+)]")
local PARAM_TYPE = regex.new([[:\s*(?:\*|\?|\[\]|const\s+)*([A-Z]\w*(?:\.[A-Z]\w*)?)\b]])
local BORING = { Self = true, Allocator = true, Io = true, T = true, Error = true }
local MAKER = regex.new([[^(?:from|init|limited|unlimited|of)]])
--- Deprecated in favor of `findScalar`. / Deprecated; use `SafeAllocator` instead.
local INSTEAD = regex.new([[(?i)Deprecated(?:\s+in favou?r of|[,;:]?\s+use)\s+`((?:std\.)?\w+(?:\.\w+)*)`]])
local VALUE = regex.new([[^\s*(\w+)\s*(?:,|=)]])
local ENUM = regex.new([[=\s*enum\b]])

local function groups(re, s)
  local out = {}
  for _, m in ipairs(re:find_all(s)) do
    out[#out + 1] = m[3]
  end
  return out
end

local function first_group(re, s, n)
  local a, _, g = re:find(s)
  if not a then return nil end
  return g[n or 1] or nil
end

--- The name a `pub fn|const|var` declaration on [line] declares, or nil (DECL, without the regex engine:
--- std's files are long).
local function decl_name(line)
  local rest = line:match("^%s*pub%s+(.*)$")
  if not rest then return nil end
  rest = rest:match("^inline%s+(.*)$") or rest
  local kw, name = rest:match("^(%a+)%s+([%w_]+)")
  if kw == "fn" or kw == "const" or kw == "var" then return name end
  return nil
end

local function width(s)
  return #(s:match("^%s*"))
end

local Std = {}
Std.__index = Std

--- The std found in folder [std] (its lib/std).
function M.new(std)
  return setmetatable({ std = std, files = {} }, Std)
end

function Std:lines(path)
  if self.files[path] == nil then
    local text = util.read_file(path)
    self.files[path] = text and util.lines(text) or false
    if text and self.files[path][#self.files[path]] == "" then table.remove(self.files[path]) end
  end
  return self.files[path] or nil
end

local function is_file(path)
  local s = vim.uv.fs_stat(path)
  return s and s.type == "file"
end

--- std.zig, then std's top-level files by name: where a bare name like `SafeAllocator` is declared.
function Std:top_files()
  if not self.top then
    local names = {}
    for name, kind in vim.fs.dir(self.std) do
      if kind == "file" and name:match("%.zig$") then names[#names + 1] = name end
    end
    table.sort(names)
    self.top = { self.std .. "/std.zig" }
    for _, n in ipairs(names) do
      self.top[#self.top + 1] = self.std .. "/" .. n
    end
  end
  return self.top
end

local function split_name(type)
  return util.filter(vim.split(type, ".", { plain = true }), function(p) return p ~= "" end)
end

--- The line of the outermost `pub` declaration of [name] between [from] and [to].
local function declaration(lines, from, to, name)
  local best, best_width
  for i = from, math.min(to, #lines) do
    if decl_name(lines[i]) == name then
      local w = width(lines[i])
      if not best or w < best_width then
        best, best_width = i, w
      end
    end
  end
  return best
end

--- `pub` declarations at exactly [indent] between lines [from] and [to], as { name, signature }.
local function declarations(lines, from, to, indent)
  local out = {}
  for i = from, to do
    local line = lines[i]
    if line and util.starts_with(line, indent) and not line:sub(#indent + 1, #indent + 1):match("^%s$") then
      local name = decl_name(line)
      if name and not util.starts_with(name, "zigdym_") then
        -- Signatures may span lines; stop at the body, the value or the end of the declaration.
        local text = ""
        for j = i, math.min(i + 11, #lines) do
          local part = util.trim((util.split_comment(lines[j])))
          if part ~= "" then
            text = (text == "" or util.ends_with(text, "(")) and (text .. part) or (text .. " " .. part)
            if util.ends_with(part, "{") or util.ends_with(part, ";") or part:find(" = ", 1, true) then break end
          end
        end
        local signature = text:gsub("%(%s+", "("):gsub(",%s*%)", ")")
        local eq = signature:find(" = ", 1, true)
        if eq then signature = signature:sub(1, eq - 1) end
        signature = signature:gsub("{$", "")
        signature = util.trim(signature):sub(1, MAX_SIGNATURE)
        out[#out + 1] = { name, signature }
      end
    end
  end
  return out
end

--- A declaration: its file's [lines], [header] its line (nil for a whole file), [stop] where its body closes.
function Std:in_file(file, path, depth)
  depth = depth or 0
  local lines = self:lines(file)
  if not lines then return nil end
  if #path == 0 then return { lines = lines } end
  local header = declaration(lines, 1, #lines, path[1])
  if not header then return nil end
  -- `pub const X = @import("x.zig");` (or `.X` of it): follow it into that file.
  local a, _, g = IMPORT:find(lines[header])
  if a then
    if depth > 3 then return nil end
    local target = vim.fs.dirname(file) .. "/" .. g[1]
    if not is_file(target) then return nil end
    local rest = split_name(g[2] or "")
    vim.list_extend(rest, vim.list_slice(path, 2))
    return self:in_file(target, rest, depth + 1)
  end
  local decl = { lines = lines, header = header, stop = functions.body_end(lines, header) }
  -- Deeper names, like `Io.Duration`: declarations inside this one's body.
  for k = 2, #path do
    if not decl.stop then return nil end
    local inner = declaration(lines, decl.header + 1, decl.stop, path[k])
    if not inner then return nil end
    decl = { lines = lines, header = inner, stop = functions.body_end(lines, inner) }
  end
  return decl
end

function Std:find(type)
  local parts = split_name(type)
  -- The longest start of the name that is a file; the rest are declarations inside it.
  for split = #parts, 1, -1 do
    local file = self.std .. "/" .. table.concat(vim.list_slice(parts, 1, split), "/") .. ".zig"
    if is_file(file) then return self:in_file(file, vim.list_slice(parts, split + 1)) end
  end
  -- A name like `SafeAllocator`: declared in one of std's top-level files (heap.zig, here).
  for _, file in ipairs(self:top_files()) do
    local d = self:in_file(file, parts)
    if d then return d end
  end
  return nil
end

--- The public members of the std type or function result named like `array_list.Aligned`, as
--- { name, signature }; nil if there is no such declaration.
function Std:members(type)
  local decl = self:find(type)
  if not decl then return nil end
  if not decl.header then return declarations(decl.lines, 1, #decl.lines, "") end
  local stop = decl.stop
  local indent
  if stop then
    for i = decl.header + 1, stop do
      if decl_name(decl.lines[i]) then
        local w = width(decl.lines[i])
        if not indent or w < indent then indent = w end
      end
    end
  end
  -- A type (or a function returning one) lists its members; anything else is its own signature.
  if stop and indent then return declarations(decl.lines, decl.header + 1, stop, string.rep(" ", indent)) end
  return declarations(decl.lines, decl.header, decl.header, util.indent_of(decl.lines[decl.header]))
end

--- The values of the std enum named [type], or nil if it isn't one.
function Std:values(type)
  local decl = self:find(type)
  if not decl or not decl.header or not decl.stop then return nil end
  if not ENUM:test(decl.lines[decl.header]) then return nil end
  local body = vim.list_slice(decl.lines, decl.header + 1, decl.stop - 1)
  local indent
  for _, l in ipairs(body) do
    if not util.is_blank(l) and not util.starts_with(util.trim(l), "//") then
      local w = width(l)
      if not indent or w < indent then indent = w end
    end
  end
  if not indent then return nil end
  local out = {}
  for _, l in ipairs(body) do
    if width(l) == indent then
      local v = first_group(VALUE, l)
      if v and v ~= "_" then out[#out + 1] = v end
    end
  end
  return out
end

--- Whether std declares [name], like `mem.trimStart`.
function Std:has(name)
  return self:find(name) ~= nil
end

--- The doc comment of [name] if it says the declaration is deprecated.
function Std:deprecation(name)
  local decl = self:find(name)
  if not decl or not decl.header then return nil end
  local docs = {}
  local i = decl.header - 1
  while i >= 1 and util.starts_with(util.trim(decl.lines[i]), "///") do
    table.insert(docs, 1, util.trim(util.trim(decl.lines[i]):sub(4)))
    i = i - 1
  end
  local doc = table.concat(docs, " ")
  if doc:lower():find("deprecated", 1, true) then return doc end
  return nil
end

--- What std says to use instead of the deprecated [name], as code names it from `std`, if the note
--- names one declaration that exists: `mem.indexOf` -> `std.mem.find`.
function Std:replacement(name)
  local note = self:deprecation(name)
  if not note then return nil end
  local named = first_group(INSTEAD, note)
  if not named then return nil end
  named = named:gsub("^std%.", "")
  local owner = name:match("^(.*)%.[^.]*$")
  local candidates = {}
  if owner and owner ~= "" then candidates[#candidates + 1] = owner .. "." .. named end
  candidates[#candidates + 1] = named
  for _, candidate in ipairs(candidates) do
    if self:has(candidate) then return "std." .. candidate end
  end
  return nil
end

--- The public members of [type] std doesn't deprecate, and for each deprecated one the member it names
--- instead (false if none): `indexOf` -> `find`.
function Std:current_members(type)
  local all = self:members(type)
  if not all then return nil end
  local decl = self:find(type)
  local from = decl.header and decl.header + 1 or 1
  local to = decl.stop or #decl.lines
  local deprecated = {}
  local names = {}
  for _, m in ipairs(all) do
    names[m[1]] = true
  end
  -- Where each name is first declared in the range, in one pass.
  local first_at = {}
  for i = from, math.min(to, #decl.lines) do
    local name = decl_name(decl.lines[i])
    if name and names[name] and not first_at[name] then first_at[name] = i end
  end
  for _, m in ipairs(all) do
    local name = m[1]
    local at = first_at[name]
    if at then
      local docs = {}
      local i = at - 1
      while i >= 1 and util.starts_with(util.trim(decl.lines[i]), "///") do
        docs[#docs + 1] = util.trim(decl.lines[i]):sub(4)
        i = i - 1
      end
      local doc = table.concat(docs, " ")
      if doc:lower():find("deprecated", 1, true) then
        local instead = first_group(INSTEAD, doc)
        instead = instead and instead:match("([^.]+)$") or nil
        deprecated[name] = (instead and names[instead]) and instead or false
      end
    end
  end
  return util.filter(all, function(m) return deprecated[m[1]] == nil end), deprecated
end

--- [type] as code names it from `std`: `Allocator.print` is `std.mem.Allocator.print`.
function Std:qualified(type)
  local parts = split_name(type)
  for n = #parts, 1, -1 do
    if is_file(self.std .. "/" .. table.concat(vim.list_slice(parts, 1, n), "/") .. ".zig") then return "std." .. type end
  end
  for _, file in ipairs(self:top_files()) do
    if self:in_file(file, parts) then
      local base = vim.fs.basename(file)
      if base == "std.zig" then return "std." .. type end
      return "std." .. base:gsub("%.zig$", "") .. "." .. type
    end
  end
  return "std." .. type
end

--- The words of a name: GeneralPurposeAllocator -> general, purpose, allocator (short ones left out).
local function words(name)
  local out = {}
  local spaced = name:gsub("([a-z0-9])([A-Z])", "%1_%2")
  for w in spaced:gmatch("[^_]+") do
    if #w >= 4 then out[#out + 1] = w:lower() end
  end
  return out
end

local function stable_sort(list, rank)
  local decorated = {}
  for i, v in ipairs(list) do
    decorated[i] = { v, rank(v), i }
  end
  table.sort(decorated, function(a, b)
    if a[2] ~= b[2] then return a[2] < b[2] end
    return a[3] < b[3]
  end)
  return util.map(decorated, function(d) return d[1] end)
end

--- Lines describing what an error is about: the types [message] names, the declarations zig's notes
--- point at ([hints]), and in [param_types] (the types the function receives) the members [code] calls
--- or the error says are missing. Then how to make the values those signatures take. Nil if nothing.
function Std:facts(message, code, hints, param_types)
  local used = {}
  for _, g in ipairs(groups(USED, code)) do
    used[g[1]] = true
  end
  local missing = first_group(NO_MEMBER, message)
  local out = {}
  local signatures = {} -- { owner type, signature } to explain
  local types = {}
  for _, g in ipairs(groups(TYPE, message)) do
    types[#types + 1] = g[1]
  end
  for _, g in ipairs(groups(NAME, message)) do
    types[#types + 1] = g[1]
  end
  types = util.unique(util.map(types, function(t) return (t:gsub("^std%.", "")) end))
  local missing_words = {}
  for _, w in ipairs(missing and words(missing) or {}) do
    missing_words[w] = true
  end
  for _, type in ipairs(types) do
    local members = self:members(type)
    if members then
      local ranked = stable_sort(members, function(m)
        local name = m[1]
        if missing and (util.starts_with(name, missing) or util.starts_with(missing, name)) then return 0 end
        -- GeneralPurposeAllocator -> SafeAllocator, DebugAllocator
        if util.any(words(name), function(w) return missing_words[w] end) then return 1 end
        if used[name] then return 1 end
        if name == "empty" or util.starts_with(name, "init") or name == "deinit" then return 2 end
        return 3
      end)
      ranked = vim.list_slice(ranked, 1, MAX_MEMBERS)
      out[#out + 1] = self:qualified(type) .. " has:\n" .. table.concat(util.map(ranked, function(m) return "  " .. m[2] end), "\n")
    end
  end
  -- zig's "declared here" notes point at the exact declaration.
  for _, hint in ipairs(hints or {}) do
    local a, _, g = PLACE:find(hint)
    if a then
      local path, line = g[1], tonumber(g[2])
      local lines = self:lines(self.std .. "/" .. path)
      if lines and lines[line] then
        local signature = declarations(lines, line, line, util.indent_of(lines[line]))[1]
        if signature then
          local owner = path:gsub("%.zig$", ""):gsub("/", ".")
          if not util.any(out, function(o) return o:find(signature[2], 1, true) ~= nil end) then
            out[#out + 1] = "std." .. owner .. " has:\n  " .. signature[2]
          end
          signatures[#signatures + 1] = { owner, signature[2] }
        end
      end
    end
  end
  -- The types the function receives: what it calls on them, or what the error says is missing.
  for _, type in ipairs(util.unique(util.map(param_types or {}, function(t) return (t:gsub("^std%.", "")) end))) do
    local members = self:members(type)
    if members then
      local wanted = util.filter(members, function(m)
        local name = m[1]
        return used[name] or (missing ~= nil and (util.starts_with(name, missing) or util.starts_with(missing, name)))
      end)
      if #wanted > 0 then
        out[#out + 1] = self:qualified(type) .. " has:\n" .. table.concat(util.map(wanted, function(m) return "  " .. m[2] end), "\n")
        for _, m in ipairs(wanted) do
          signatures[#signatures + 1] = { type, m[2] }
        end
      end
    end
  end
  -- How to make the values those signatures take (constructors, enum values).
  local explained = {}
  for _, s in ipairs(signatures) do
    local owner, signature = s[1], s[2]
    local after = signature:match("%((.*)$") or signature
    for _, g in ipairs(groups(PARAM_TYPE, after)) do
      local param = g[1]
      if not BORING[param] and not explained[param] then
        explained[param] = true
        local full = param:find(".", 1, true) and param or (owner .. "." .. param)
        local values = self:values(full)
        local makers = util.filter(self:members(full) or {}, function(m)
          return MAKER:test(m[1]) or util.starts_with(m[2], "pub const")
        end)
        makers = vim.list_slice(makers, 1, 6)
        if (values and #values > 0) or #makers > 0 then
          local text = self:qualified(full) .. ":"
          if values and #values > 0 then
            text = text .. "\n  values: " .. table.concat(util.map(values, function(v) return "." .. v end), ", ")
          end
          for _, m in ipairs(makers) do
            text = text .. "\n  " .. m[2]
          end
          out[#out + 1] = text
        end
      end
    end
  end
  if #out == 0 then return nil end
  return table.concat(out, "\n")
end

return M
