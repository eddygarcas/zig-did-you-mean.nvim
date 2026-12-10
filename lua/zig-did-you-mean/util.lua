local M = {}

--- [s] split at "\n", keeping empty lines (Kotlin's split("\n")).
function M.lines(s)
  return vim.split(s, "\n", { plain = true })
end

function M.trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

function M.trim_end(s)
  return (s:gsub("%s+$", ""))
end

function M.indent_of(s)
  return s:match("^%s*")
end

function M.is_blank(s)
  return s:match("^%s*$") ~= nil
end

function M.starts_with(s, prefix)
  return s:sub(1, #prefix) == prefix
end

function M.ends_with(s, suffix)
  return suffix == "" or s:sub(-#suffix) == suffix
end

function M.contains(s, part)
  return s:find(part, 1, true) ~= nil
end

--- Lines [from]..[to] (1-based, inclusive) of [lines], joined with "\n".
function M.join(lines, from, to)
  local out = {}
  for i = from or 1, to or #lines do
    out[#out + 1] = lines[i]
  end
  return table.concat(out, "\n")
end

--- A line's code and its `//` comment (nil if none), ignoring `//` inside string and char literals.
function M.split_comment(line)
  local quote
  local i = 1
  while i <= #line do
    local c = line:sub(i, i)
    if quote and c == "\\" then
      i = i + 1
    elseif quote and c == quote then
      quote = nil
    elseif not quote and (c == '"' or c == "'") then
      quote = c
    elseif not quote and line:sub(i, i + 1) == "//" then
      return line:sub(1, i - 1), line:sub(i)
    end
    i = i + 1
  end
  return line, nil
end

local CONTEXT = 20

--- The lines around [line], the line itself marked `>>`: what the model is shown, and a cache key.
function M.excerpt(lines, line)
  local out = {}
  for i = math.max(1, line - CONTEXT), math.min(#lines, line + CONTEXT) do
    out[#out + 1] = (i == line and ">> " or "   ") .. lines[i]
  end
  return table.concat(out, "\n")
end

function M.read_file(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  return text
end

--- Writes [text] to [path] through a temporary file, so a reader never sees half of it.
function M.write_file(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local temp = path .. ".tmp"
  local f = assert(io.open(temp, "wb"))
  f:write(text)
  f:close()
  assert(vim.uv.fs_rename(temp, path))
end

function M.read_json(path)
  local text = M.read_file(path)
  if not text or text == "" then return nil end
  local ok, value = pcall(vim.json.decode, text, { luanil = { object = true, array = true } })
  return ok and value or nil
end

function M.write_json(path, value)
  M.write_file(path, vim.json.encode(value))
end

--- The plugin's own folder (where data/ is).
function M.root()
  local source = debug.getinfo(1, "S").source:sub(2)
  return vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(source)))
end

--- Deletes [path] and what is in it without following symbolic links: the mirrors of a project
--- link to the user's own files, which must stay.
function M.rm_rf(path)
  local stat = vim.uv.fs_lstat(path)
  if not stat then return end
  if stat.type == "directory" then
    local dir = vim.uv.fs_scandir(path)
    if dir then
      while true do
        local name = vim.uv.fs_scandir_next(dir)
        if not name then break end
        M.rm_rf(path .. "/" .. name)
      end
    end
    vim.uv.fs_rmdir(path)
  else
    vim.uv.fs_unlink(path)
  end
end

--- A new empty folder for temporary files, under Neovim's own temporary folder ($TMPDIR).
function M.temp_dir(prefix)
  local base = vim.fn.tempname()
  local dir = base .. "-" .. (prefix or "zigdym")
  vim.fn.mkdir(dir, "p")
  return dir
end

function M.unique(list)
  local seen, out = {}, {}
  for _, v in ipairs(list) do
    if not seen[v] then
      seen[v] = true
      out[#out + 1] = v
    end
  end
  return out
end

function M.map(list, fn)
  local out = {}
  for i, v in ipairs(list) do
    out[#out + 1] = fn(v, i)
  end
  return out
end

function M.filter(list, fn)
  local out = {}
  for i, v in ipairs(list) do
    if fn(v, i) then out[#out + 1] = v end
  end
  return out
end

function M.any(list, fn)
  for i, v in ipairs(list) do
    if fn(v, i) then return true end
  end
  return false
end

--- Escapes [s] for use in a Lua pattern.
function M.pesc(s)
  return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

return M
