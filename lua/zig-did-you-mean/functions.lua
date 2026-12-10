-- Functions and test blocks found by their text alone, so it works on any file, even with mistakes elsewhere.
local util = require("zig-did-you-mean.util")
local regex = require("zig-did-you-mean.regex")

local M = {}

local HEADER = regex.new([[^\s*(?:pub\s+)?(?:(?:export|extern|inline|noinline)\s+)*fn\s+@?[A-Za-z_"]|^\s*test\b]])

--- The line (1-based) where the body opened on line [from] closes; nil for a declaration without a body.
function M.body_end(lines, from)
  local depth, opened = 0, false
  for index = from, #lines do
    local line = lines[index]
    if not line:match("^%s*\\\\") then -- not a line of a multiline string
      local quote
      local i = 1
      while i <= #line do
        local c = line:sub(i, i)
        if quote and c == "\\" then
          i = i + 1
        elseif quote and c == quote then
          quote = nil
        elseif quote then
          -- inside a literal
        elseif c == '"' or c == "'" then
          quote = c
        elseif line:sub(i, i + 1) == "//" then
          break
        elseif c == ";" and not opened and depth == 0 then
          return nil
        elseif c == "{" then
          depth = depth + 1
          opened = true
        elseif c == "}" then
          depth = depth - 1
          -- A brace closing before another opens was a return type, such as `error{A}!void {`.
          if depth == 0 and opened then
            local rest = util.split_comment(line:sub(i + 1))
            if not rest:find("{", 1, true) then return index end
          end
        end
        i = i + 1
      end
    end
  end
  return nil
end

--- The functions and test blocks of [lines]: { start, stop (1-based, inclusive), text }.
function M.find(lines)
  local found = {}
  local i = 1
  while i <= #lines do
    local stop = HEADER:test(lines[i]) and M.body_end(lines, i) or nil
    if stop then
      found[#found + 1] = { start = i, stop = stop, text = util.join(lines, i, stop) }
      i = stop + 1 -- functions inside a function belong to it
    else
      i = i + 1
    end
  end
  return found
end

--- The function holding 1-based [line], if any.
function M.at(lines, line)
  for _, f in ipairs(M.find(lines)) do
    if line >= f.start and line <= f.stop then return f end
  end
  return nil
end

return M
