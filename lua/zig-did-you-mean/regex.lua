-- A small backtracking regular expression engine for the Java-style patterns of concepts.md.
-- Lua patterns can't express them (alternation, groups, \b, backreferences), and Vim's regex syntax
-- differs, so the catalogue is matched with the syntax it was written in. Supported: literals and
-- escapes, `.`, classes `[...]` with ranges, negation and \s \S \w \W \d \D inside, groups `( )`,
-- `(?: )`, alternation, `* + ? {n} {n,} {n,m}` with lazy `?`, `^ $` (multiline with `(?m)`),
-- `\A \z \Z \b \B`, backreferences `\1`..`\9`, lookahead `(?= )` `(?! )`, and the flags `(?m) (?s) (?i)`.
-- Strings are bytes; \w and \s are ASCII, as in Java by default.

local M = {}

local function is_word(c)
  return c and (c == 95 or (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122))
end
local function is_space(c)
  return c == 32 or (c and c >= 9 and c <= 13)
end
local function is_digit(c)
  return c and c >= 48 and c <= 57
end

local CLASS = {
  s = is_space,
  S = function(c) return not is_space(c) end,
  w = is_word,
  W = function(c) return not is_word(c) end,
  d = is_digit,
  D = function(c) return not is_digit(c) end,
}
local ESCAPED = { n = 10, t = 9, r = 13, f = 12, v = 11, e = 27, ["0"] = 0 }

local Parser = {}
Parser.__index = Parser

local function perror(p, msg)
  error(("regex %q at %d: %s"):format(p.src, p.i, msg), 0)
end

function Parser:peek(o)
  return self.src:sub(self.i + (o or 0), self.i + (o or 0))
end

function Parser:alt()
  local branches = { self:seq() }
  while self:peek() == "|" do
    self.i = self.i + 1
    branches[#branches + 1] = self:seq()
  end
  return { t = "alt", branches }
end

function Parser:seq()
  local items = {}
  while self.i <= #self.src do
    local c = self:peek()
    if c == "|" or c == ")" then break end
    local atom = self:atom()
    if atom then
      atom = self:quantified(atom)
      items[#items + 1] = atom
    end
  end
  return items
end

function Parser:quantified(atom)
  local c = self:peek()
  local min, max
  if c == "*" then
    min, max = 0, math.huge
  elseif c == "+" then
    min, max = 1, math.huge
  elseif c == "?" then
    min, max = 0, 1
  elseif c == "{" then
    local a, b, close = self.src:match("^{(%d*)(,?%d*)}()", self.i)
    if not a or a == "" then return atom end
    min = tonumber(a)
    if b == "" then
      max = min
    elseif b == "," then
      max = math.huge
    else
      max = tonumber(b:sub(2))
    end
    self.i = close - 1
  else
    return atom
  end
  self.i = self.i + 1
  local lazy = false
  if self:peek() == "?" then
    lazy = true
    self.i = self.i + 1
  elseif self:peek() == "+" then
    self.i = self.i + 1 -- possessive: treated as greedy
  end
  return { t = "rep", node = atom, min = min, max = max, lazy = lazy }
end

function Parser:escape_in_class()
  -- after the backslash
  local c = self:peek()
  self.i = self.i + 1
  if CLASS[c] then return { fn = CLASS[c] } end
  if ESCAPED[c] then return { byte = ESCAPED[c] } end
  if c == "x" then
    local hex = self.src:sub(self.i, self.i + 1)
    self.i = self.i + 2
    return { byte = tonumber(hex, 16) }
  end
  return { byte = c:byte() }
end

function Parser:class()
  -- after the [
  local set = { t = "set", neg = false, items = {} }
  if self:peek() == "^" then
    set.neg = true
    self.i = self.i + 1
  end
  local first = true
  while true do
    if self.i > #self.src then perror(self, "unclosed [") end
    local c = self:peek()
    if c == "]" and not first then
      self.i = self.i + 1
      break
    end
    first = false
    local item
    if c == "\\" then
      self.i = self.i + 1
      item = self:escape_in_class()
    else
      item = { byte = c:byte() }
      self.i = self.i + 1
    end
    if item.byte and self:peek() == "-" and self:peek(1) ~= "]" and self:peek(1) ~= "" then
      self.i = self.i + 1
      local hi
      if self:peek() == "\\" then
        self.i = self.i + 1
        hi = self:escape_in_class().byte
      else
        hi = self:peek():byte()
        self.i = self.i + 1
      end
      item = { lo = item.byte, hi = hi }
    end
    set.items[#set.items + 1] = item
  end
  return set
end

function Parser:atom()
  local c = self:peek()
  self.i = self.i + 1
  if c == "(" then
    local node
    if self:peek() == "?" then
      local kind = self:peek(1)
      if kind == ":" then
        self.i = self.i + 2
        node = { t = "group", alt = self:alt() }
      elseif kind == "=" or kind == "!" then
        self.i = self.i + 2
        node = { t = "look", neg = kind == "!", alt = self:alt() }
      else
        local flags, close = self.src:match("^%?([msix%-]+)()", self.i)
        if not flags then perror(self, "unsupported group") end
        self.i = close
        local on = flags:match("^[^%-]*")
        for f in on:gmatch(".") do
          self.flags[f] = true
        end
        if self:peek() == ")" then
          self.i = self.i + 1
          return nil
        elseif self:peek() == ":" then
          self.i = self.i + 1
          node = { t = "group", alt = self:alt() }
        else
          perror(self, "bad flags")
        end
      end
    else
      self.ncap = self.ncap + 1
      local n = self.ncap
      node = { t = "group", cap = n, alt = self:alt() }
    end
    if self:peek() ~= ")" then perror(self, "missing )") end
    self.i = self.i + 1
    return node
  elseif c == "[" then
    return self:class()
  elseif c == "." then
    return { t = "any" }
  elseif c == "^" then
    return { t = "bol" }
  elseif c == "$" then
    return { t = "eol" }
  elseif c == "\\" then
    local e = self:peek()
    self.i = self.i + 1
    if CLASS[e] then return { t = "set", neg = false, items = { { fn = CLASS[e] } } } end
    if e == "b" then return { t = "wordb" } end
    if e == "B" then return { t = "nwordb" } end
    if e == "A" then return { t = "start" } end
    if e == "z" then return { t = "end" } end
    if e == "Z" then return { t = "endnl" } end
    if e:match("%d") and e ~= "0" then return { t = "backref", n = tonumber(e) } end
    if ESCAPED[e] then return { t = "char", byte = ESCAPED[e] } end
    return { t = "char", byte = e:byte() }
  else
    return { t = "char", byte = c:byte() }
  end
end

local function lower(b)
  if b >= 65 and b <= 90 then return b + 32 end
  return b
end

local function in_set(set, b, icase)
  local hit = false
  for _, item in ipairs(set.items) do
    if item.fn then
      if item.fn(b) then hit = true end
    elseif item.lo then
      if b >= item.lo and b <= item.hi then hit = true end
      if icase and lower(b) >= lower(item.lo) and lower(b) <= lower(item.hi) then hit = true end
    elseif item.byte == b or (icase and lower(item.byte) == lower(b)) then
      hit = true
    end
    if hit then break end
  end
  if set.neg then return not hit end
  return hit
end

-- The matcher: m(node, i, k) tries node at byte i and calls k(j) with where it ended; the first
-- k that succeeds ends the search (returns the final position).
local function matcher(re, s)
  local n = #s
  local caps = {}
  local flags = re.flags
  local m, seq

  local function alt(node, i, k)
    for _, branch in ipairs(node[1]) do
      local r = seq(branch, 1, i, k)
      if r then return r end
    end
    return nil
  end

  seq = function(items, idx, i, k)
    if idx > #items then return k(i) end
    return m(items[idx], i, function(j)
      return seq(items, idx + 1, j, k)
    end)
  end

  local single = { char = true, any = true, set = true }

  local function rep(node, count, i, k)
    -- One character at a time: a loop rather than recursion, so long texts don't run out of stack.
    if count == 0 and single[node.node.t] then
      local limit = i
      while limit - i < node.max and m(node.node, limit, function(j) return j end) do
        limit = limit + 1
      end
      local most = limit - i
      if most < node.min then return nil end
      if node.lazy then
        for c = node.min, most do
          local r = k(i + c)
          if r then return r end
        end
      else
        for c = most, node.min, -1 do
          local r = k(i + c)
          if r then return r end
        end
      end
      return nil
    end
    local function more()
      if count >= node.max then return nil end
      return m(node.node, i, function(j)
        if j == i and count >= node.min then return nil end -- an empty iteration: no progress
        return rep(node, count + 1, j, k)
      end)
    end
    if count < node.min then return more() end
    if node.lazy then
      return k(i) or more()
    end
    return more() or k(i)
  end

  m = function(node, i, k)
    local t = node.t
    if t == "char" then
      local b = s:byte(i)
      if b and (b == node.byte or (flags.i and lower(b) == lower(node.byte))) then return k(i + 1) end
      return nil
    elseif t == "any" then
      local b = s:byte(i)
      if b and (flags.s or b ~= 10) then return k(i + 1) end
      return nil
    elseif t == "set" then
      local b = s:byte(i)
      if b and in_set(node, b, flags.i) then return k(i + 1) end
      return nil
    elseif t == "alt" then
      return alt(node, i, k)
    elseif t == "group" then
      if not node.cap then return alt(node.alt, i, k) end
      local old = caps[node.cap]
      local r = alt(node.alt, i, function(j)
        local before = caps[node.cap]
        caps[node.cap] = { i, j }
        local r2 = k(j)
        if not r2 then caps[node.cap] = before end
        return r2
      end)
      if not r then caps[node.cap] = old end
      return r
    elseif t == "rep" then
      return rep(node, 0, i, k)
    elseif t == "bol" then
      if i == 1 or (flags.m and s:byte(i - 1) == 10) then return k(i) end
      return nil
    elseif t == "eol" then
      if i == n + 1 or (flags.m and s:byte(i) == 10) or (not flags.m and i == n and s:byte(i) == 10) then return k(i) end
      return nil
    elseif t == "start" then
      if i == 1 then return k(i) end
      return nil
    elseif t == "end" then
      if i == n + 1 then return k(i) end
      return nil
    elseif t == "endnl" then
      if i == n + 1 or (i == n and s:byte(i) == 10) then return k(i) end
      return nil
    elseif t == "wordb" or t == "nwordb" then
      local at = (is_word(s:byte(i - 1)) and true or false) ~= (is_word(s:byte(i)) and true or false)
      if i == 1 then at = is_word(s:byte(i)) and true or false end
      if (t == "wordb") == at then return k(i) end
      return nil
    elseif t == "backref" then
      local cap = caps[node.n]
      if not cap then return nil end
      local text = s:sub(cap[1], cap[2] - 1)
      if s:sub(i, i + #text - 1) == text then return k(i + #text) end
      return nil
    elseif t == "look" then
      local saved = vim.deepcopy(caps)
      local found = alt(node.alt, i, function(j) return j end)
      if node.neg then
        caps = saved
        if found then return nil end
        return k(i)
      end
      if not found then return nil end
      return k(i)
    end
    error("unknown node " .. tostring(t))
  end

  return {
    at = function(start)
      for key in pairs(caps) do
        caps[key] = nil
      end
      local e = alt(re.root, start, function(j) return j end)
      return e, caps
    end,
  }
end

local Regex = {}
Regex.__index = Regex

--- Compiles [pattern]; errors on syntax it doesn't support.
function M.new(pattern)
  local p = setmetatable({ src = pattern, i = 1, ncap = 0, flags = {} }, Parser)
  local root = p:alt()
  if p.i <= #pattern then perror(p, "unbalanced )") end
  return setmetatable({ pattern = pattern, root = root, flags = p.flags, ncap = p.ncap }, Regex)
end

--- The first match in [s] from [init]: start, end (inclusive) and the captured strings; nil if none.
function Regex:find(s, init)
  local mt = matcher(self, s)
  for start = init or 1, #s + 1 do
    local e, caps = mt.at(start)
    if e then
      local groups = {}
      for g = 1, self.ncap do
        local c = caps[g]
        groups[g] = c and s:sub(c[1], c[2] - 1) or false
      end
      return start, e - 1, groups
    end
  end
  return nil
end

--- True if the pattern is found anywhere in [s] (Kotlin's containsMatchIn).
function Regex:test(s)
  return self:find(s) ~= nil
end

--- Every match in [s], as { start, stop, groups }.
function Regex:find_all(s)
  local out, init = {}, 1
  while init <= #s + 1 do
    local a, b, groups = self:find(s, init)
    if not a then break end
    out[#out + 1] = { a, b, groups }
    init = b >= a and b + 1 or a + 1
  end
  return out
end

return M
