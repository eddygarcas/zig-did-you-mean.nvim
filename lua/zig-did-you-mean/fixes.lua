-- Saved fixes (a port of SavedFixes.kt): fixes the compiler accepted, kept on disk so the same mistake
-- is fixed again without the model, and fixes the learner rejected, so they are never suggested again.
-- A mistake is known by its shape: names become numbered blanks, so a fix learned for
-- `var intro: [100]u8 = .{"0" ** intro.len};` also fits the same mistake with other names. Literals
-- stay as they are: a fix for "0" says nothing about what "x" should become.
local util = require("zig-did-you-mean.util")
local regex = require("zig-did-you-mean.regex")

local M = {}

local BLANK = "\0"
local TOKEN = regex.new([[\s+|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|@"(?:\\.|[^"\\])*"|@?[A-Za-z_]\w*|0[xob]\w+|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?|.|\n]])
local KEYWORDS = {}
for _, k in ipairs({
  "addrspace", "align", "allowzero", "and", "anyframe", "anytype", "asm", "break", "callconv", "catch",
  "comptime", "const", "continue", "defer", "else", "enum", "errdefer", "error", "export", "extern", "false",
  "fn", "for", "if", "inline", "linksection", "noalias", "noinline", "nosuspend", "null", "opaque", "or",
  "orelse", "packed", "pub", "resume", "return", "struct", "suspend", "switch", "test", "threadlocal", "true",
  "try", "undefined", "union", "unreachable", "var", "volatile", "while", "_",
}) do
  KEYWORDS[k] = true
end
local PRIMITIVE = regex.new([[^(?:[iu]\d+|f(?:16|32|64|80|128)|usize|isize|bool|void|type|anyerror|anyopaque|noreturn|comptime_int|comptime_float|c_\w+)$]])

--- The error for rewrites of working code found by a model's review; kept for the key's shape.
M.REVIEW = "model review"

function M.tokens(text)
  local out = {}
  for _, m in ipairs(TOKEN:find_all(text)) do
    out[#out + 1] = text:sub(m[1], m[2])
  end
  return out
end

function M.is_name(token)
  return token:match("^[%a_]") ~= nil and not KEYWORDS[token]
end

--- Names that mean the same in every file: std and the primitive types.
function M.is_known(token)
  return token == "std" or PRIMITIVE:test(token)
end

local function index_of(list, v)
  for i, x in ipairs(list) do
    if x == v then return i end
  end
  return nil
end

local function code(line, review)
  if review then line = (util.split_comment(line)) end
  return util.trim(line)
end

local Pattern = {}
Pattern.__index = Pattern

--- The shape of [line] failing with [error]. The error is part of the key, with the line's names
--- blanked in it too: the same shape can fail in different ways.
function M.pattern(error, line)
  local review = error == M.REVIEW
  local names = {}
  local previous, before_previous = "", ""
  local shape = {}
  for _, token in ipairs(M.tokens(code(line, review))) do
    if not util.is_blank(token) then
      local member = previous == "." and before_previous ~= "." -- not the end of a range, `0..n`
      before_previous = previous
      previous = token
      if not M.is_name(token) or (review and (member or M.is_known(token))) then
        shape[#shape + 1] = token
      else
        if not index_of(names, token) then names[#names + 1] = token end
        shape[#shape + 1] = "$" .. index_of(names, token)
      end
    end
  end
  local message = error:gsub("'([^']*)'", function(quoted)
    local parts = {}
    for _, t in ipairs(M.tokens(quoted)) do
      local i = index_of(names, t)
      parts[#parts + 1] = (i and M.is_name(t)) and ("$" .. i) or t
    end
    return "'" .. table.concat(parts) .. "'"
  end)
  return setmetatable({ key = message .. "\n" .. table.concat(shape, " "), names = names, review = review }, Pattern)
end

--- [replacement] with this line's names turned into blanks, to be filled in by render for another line.
function Pattern:template(replacement)
  local out = {}
  for _, token in ipairs(M.tokens(code(replacement, self.review))) do
    local i = index_of(self.names, token)
    out[#out + 1] = (i and M.is_name(token)) and (BLANK .. i .. BLANK) or token
  end
  return table.concat(out)
end

--- Fills [template]'s blanks with this line's names; nil if it needs a name this line lacks.
function Pattern:render(template)
  -- (By hand: a "\0" ends a pattern in LuaJIT.)
  local out, i = {}, 1
  while true do
    local a = template:find(BLANK, i, true)
    if not a then break end
    local digits, b = template:match("^(%d+)()", a + 1)
    if not digits or template:sub(b, b) ~= BLANK then
      out[#out + 1] = template:sub(i, a)
      i = a + 1
    else
      local name = self.names[tonumber(digits)]
      if not name then return nil end
      out[#out + 1] = template:sub(i, a - 1) .. name
      i = b + 1
    end
  end
  out[#out + 1] = template:sub(i)
  return table.concat(out)
end

---------------------------------------------------------------------------------------------------
-- The store: { key -> { template, reason } } and the rejected "key\ntemplate"s, newest last.

local MAX = 2000

local Store = {}
Store.__index = Store

--- A store kept in [path] (JSON), or only in memory when path is nil. An unreadable file starts again.
function M.store(path)
  local self = setmetatable({ path = path, order = {}, fixes = {}, rejected = {}, rejected_order = {} }, Store)
  local data = path and util.read_json(path)
  if type(data) == "table" and type(data.fixes) == "table" and type(data.rejected) == "table" then
    for _, f in ipairs(data.fixes) do
      if type(f) == "table" and type(f.key) == "string" and type(f.template) == "string" then
        self:_put(f.key, { template = f.template, reason = type(f.reason) == "string" and f.reason or "" })
      end
    end
    for _, r in ipairs(data.rejected) do
      if type(r) == "string" and not self.rejected[r] then
        self.rejected[r] = true
        self.rejected_order[#self.rejected_order + 1] = r
      end
    end
  end
  return self
end

function Store:_put(key, fix)
  if self.fixes[key] then
    -- re-insert so the newest are kept when trimming
    for i, k in ipairs(self.order) do
      if k == key then
        table.remove(self.order, i)
        break
      end
    end
  end
  self.fixes[key] = fix
  self.order[#self.order + 1] = key
  while #self.order > MAX do
    self.fixes[table.remove(self.order, 1)] = nil
  end
end

function Store:find(key)
  return self.fixes[key]
end

function Store:is_rejected(key, template)
  return self.rejected[key .. "\n" .. template] == true
end

function Store:save(key, fix)
  if self:is_rejected(key, fix.template) then return end
  self:_put(key, fix)
  self:write()
end

function Store:reject(key, template)
  if self.fixes[key] and self.fixes[key].template == template then
    self.fixes[key] = nil
    for i, k in ipairs(self.order) do
      if k == key then
        table.remove(self.order, i)
        break
      end
    end
  end
  local r = key .. "\n" .. template
  if not self.rejected[r] then
    self.rejected[r] = true
    self.rejected_order[#self.rejected_order + 1] = r
  end
  while #self.rejected_order > MAX do
    self.rejected[table.remove(self.rejected_order, 1)] = nil
  end
  self:write()
end

function Store:clear()
  self.order, self.fixes, self.rejected, self.rejected_order = {}, {}, {}, {}
  self:write()
end

function Store:size()
  return #self.order
end

--- Saving is only a speed-up: fixes still work when the file can't be written.
function Store:write()
  if not self.path then return end
  local fixes = {}
  for _, k in ipairs(self.order) do
    fixes[#fixes + 1] = { key = k, template = self.fixes[k].template, reason = self.fixes[k].reason }
  end
  pcall(util.write_json, self.path, { fixes = fixes, rejected = self.rejected_order })
end

local shared
--- The store shared by all buffers: in Neovim's data folder unless setup gave another path.
function M.shared()
  if not shared then
    local path = require("zig-did-you-mean.config").options.fixes_file
    if path == nil then path = vim.fn.stdpath("data") .. "/zig-did-you-mean/saved-fixes.json" end
    shared = M.store(path ~= false and path or nil)
  end
  return shared
end

function M.set_shared(store)
  shared = store
end

return M
