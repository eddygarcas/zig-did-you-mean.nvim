-- Rewrites of single lines into the current way of writing them, each meaning exactly the same as the
-- original (a port of Idioms.kt). Rules only look at text, so when they can't know a type (array or
-- slice?) they offer several candidates and the compiler decides; a rewrite is only shown if the file
-- still compiles.
local util = require("zig-did-you-mean.util")
local regex = require("zig-did-you-mean.regex")

local M = {}

local NAME = [[[A-Za-z_]\w*]]
local OPERAND = [=[[A-Za-z_][\w.\[\]]*]=]

local function re(pattern)
  return regex.new((pattern:gsub("NAME", NAME):gsub("OPERAND", OPERAND)))
end

local function match(r, s)
  local a, b, g = r:find(s)
  if not a then return nil end
  return g, a, b
end

--- Whether brackets and quotes in [text] are balanced.
local function balanced(text)
  local depth, quote = 0, nil
  local i = 1
  while i <= #text do
    local c = text:sub(i, i)
    if quote and c == "\\" then
      i = i + 1
    elseif quote and c == quote then
      quote = nil
    elseif not quote and (c == '"' or c == "'") then
      quote = c
    elseif not quote and c:match("[%(%[{]") then
      depth = depth + 1
    elseif not quote and c:match("[%)%]}]") then
      depth = depth - 1
      if depth < 0 then return false end
    end
    i = i + 1
  end
  return depth == 0 and quote == nil
end

local POINTER = re([[^for \((&?OPERAND)\) \|\*(NAME)\| \{?\s*\2\.\* = (.+?);\s*\}?$]])
local INDEX = re([[^for \(0\.\.(OPERAND)\.len\) \|(NAME)\| \{?\s*\1\[\2\] = (.+?);\s*\}?$]])
local PLAIN_VALUE = regex.new([[^-?[\w.]+$|^'(?:\\.|[^'\\])+'$]])
local SPLAT = re([[^((?:pub )?(?:const|var) NAME)(?:: \[(\d+)\](NAME))? = \[(\d+|_)\](NAME)\{\s*(.+?)\s*\};$]])
local AS_REDUNDANT = re([[^((?:pub )?(?:const|var) NAME: (\S+) = )@as\(\s*(\S+?)\s*,\s*(.+)\);$]])
local AS_DECL = re([[^((?:pub )?(?:const|var) NAME) = @as\(\s*(\S+?)\s*,\s*(.+)\);$]])
local TYPED_LITERAL = re([[^((?:pub )?(?:const|var) NAME: (\S+) = )(\S+)\{(.*)$]])
local RETURNED_LITERAL = regex.new([[^return ([A-Z][\w.]*|[\w.]+\([^{}]*\))\{(.*)$]])
local BOOL = regex.new([[\bif \((.+?)\) (true|false) else (true|false)\b]])
local SIMPLE = regex.new([[^[\w.]+(\(.*\))?$]])
local DECL_LITERAL = re([[^((?:pub )?(?:const|var) NAME) = ((?:[\w.]+\([^;]*\)|(?:[\w.]*\.)?[A-Z]\w*))\.(empty|init)(\(.*\))?;$]])

local RULES = {
  {
    reason = "Fill memory with @memset instead of a loop.",
    apply = function(code)
      local g = match(POINTER, code) or match(INDEX, code)
      if not g then return nil end
      local target, variable, value = g[1], g[2], g[3]
      -- One plain value (no calls, which could give a different value each time), not using the element or index.
      if not PLAIN_VALUE:test(value) then return nil end
      if value:find("%f[%w_]" .. vim.pesc(variable) .. "%f[^%w_]") then return nil end
      -- An array is looped over by address (`&buf`), a slice directly: the compiler accepts only the right one.
      return { "@memset(" .. target .. ", " .. value .. ");", "@memset(&" .. target .. ", " .. value .. ");" }
    end,
  },
  {
    reason = "Fill an array with one value using @splat.",
    apply = function(code)
      local g = match(SPLAT, code)
      if not g then return nil end
      local decl, declared_length, declared_type, length, type, items = g[1], g[2] or "", g[3] or "", g[4], g[5], g[6]
      if declared_length == false then declared_length = "" end
      if declared_type == false then declared_type = "" end
      local values = util.map(vim.split((items:gsub(",+$", "")), ",", { plain = true }), util.trim)
      if #values < 3 then return nil end
      for _, v in ipairs(values) do
        if v ~= values[1] or v == "" then return nil end
      end
      if length ~= "_" and tonumber(length) ~= #values then return nil end
      if declared_type ~= "" and (declared_type ~= type or tonumber(declared_length) ~= #values) then return nil end
      return { decl .. ": [" .. #values .. "]" .. type .. " = @splat(" .. values[1] .. ");" }
    end,
  },
  {
    reason = "The declared type already says what @as would.",
    apply = function(code)
      local g = match(AS_REDUNDANT, code)
      if not g then return nil end
      local start, declared, as_type, value = g[1], g[2], g[3], g[4]
      if declared ~= as_type or not balanced(value) then return nil end
      return { start .. value .. ";" }
    end,
  },
  {
    reason = "Give the type in the declaration instead of using @as.",
    apply = function(code)
      local g = match(AS_DECL, code)
      if not g then return nil end
      local decl, type, value = g[1], g[2], g[3]
      if not balanced(value) then return nil end
      return { decl .. ": " .. type .. " = " .. value .. ";" }
    end,
  },
  {
    reason = "The type is already known, so .{ } is enough.",
    apply = function(code)
      local d = match(TYPED_LITERAL, code)
      if d and d[2] == d[3] then return { d[1] .. ".{" .. d[4] } end
      -- The compiler rejects this unless the return type is that type.
      local r = match(RETURNED_LITERAL, code)
      if not r then return nil end
      return { "return .{" .. r[2] }
    end,
  },
  {
    reason = "The condition is already a bool.",
    apply = function(code)
      local g, a, b = match(BOOL, code)
      if not g then return nil end
      local condition, yes, no = g[1], g[2], g[3]
      if yes == no or not balanced(condition) then return nil end
      local simple = SIMPLE:test(condition) and balanced(condition)
      local value
      if yes == "true" then
        value = condition
      elseif simple then
        value = "!" .. condition
      else
        value = "!(" .. condition .. ")"
      end
      return { code:sub(1, a - 1) .. value .. code:sub(b + 1) }
    end,
  },
  {
    reason = "Use a decl literal: the declared type says where .${name} comes from.",
    apply = function(code)
      -- Only well-known constructors, after something that looks like a type, so `const x = a.b;` is left alone.
      local g = match(DECL_LITERAL, code)
      if not g then return nil end
      local decl, type, constructor, args = g[1], g[2], g[3], g[4] or ""
      if args == false then args = "" end
      return { decl .. ": " .. type .. " = ." .. constructor .. args .. ";" }
    end,
  },
}

--- Rewrites for [lines] (a whole file), as { line, original, candidates, reason, key }: the first of
--- the candidates the compiler accepts is offered; key is what a rejection is saved under. Comments and
--- indentation are kept.
function M.find(lines)
  local out = {}
  for index, line in ipairs(lines) do
    local code, comment = util.split_comment(line)
    local indent = util.indent_of(code)
    local trimmed = util.trim(code)
    if trimmed ~= "" then
      local gap = code:sub(#util.trim_end(code) + 1)
      for _, rule in ipairs(RULES) do
        local rewrites = rule.apply(trimmed)
        if rewrites then
          local name = trimmed:match("[^.]*$"):gsub("%(.*$", ""):gsub(";+$", "")
          local reason = rule.reason:gsub("%${name}", function() return name end)
          out[#out + 1] = {
            line = index,
            original = line,
            candidates = util.map(rewrites, function(r) return indent .. r .. (comment and (gap .. comment) or "") end),
            reason = reason,
            key = reason,
          }
          break
        end
      end
    end
  end
  return out
end

return M
