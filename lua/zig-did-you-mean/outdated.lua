-- A copy of zig's lib folder in which every std declaration documented as "Deprecated" fails to compile
-- with its own doc comment as the message (prefixed with MARK) (a port of OutdatedStd.kt).
-- Type-checking against it shows exactly where code uses something outdated, with the compiler
-- resolving the names, so a deprecated `DoublyLinkedList.pop` is found while `ArrayList.pop` is not.
--
-- std still uses some deprecated declarations itself. Each one has an unmarked twin in the copy
-- (`zigdym_orig_<name>`), and when such a use lies on the path from the user's code, redirect points
-- that use in std at the twin. The user's own uses stay marked, in every project that shares the copy.
-- Building runs zig as processes inside async.run, so the editor never waits for it.
local util = require("zig-did-you-mean.util")
local async = require("zig-did-you-mean.async")
local regex = require("zig-did-you-mean.regex")
local functions = require("zig-did-you-mean.functions")

local M = {}

M.MARK = "zigdym-deprecated: "
--- The prefix of an unmarked twin's name.
M.TWIN = "zigdym_orig_"
--- Bumped when copies are made differently, so older ones are rebuilt.
local FORMAT = "v2"
local MARKER = regex.new([[@compileError\("zigdym-deprecated: (?:\\.|[^"\\])*"\)]])
local DEPRECATED = regex.new([[(?i)(^|[.;]\s)deprecated\b]])
local CONST = regex.new([[^(\s*pub const \w+(?:\s*:[^=]+)?\s*=\s*).*;\s*$]])
local FN = regex.new([[^\s*pub (?:inline )?fn \w+\(]])
local TIMEOUT_MS = 20000

--- The name a `pub fn|const` on [line] declares (NAMED of the original), or nil.
local function named(line)
  local rest = line:match("^%s*pub%s+(.*)$")
  if not rest then return nil end
  rest = rest:match("^inline%s+(.*)$") or rest
  local kw, name = rest:match("^(%a+)%s+([%w_]+)")
  if kw == "fn" or kw == "const" then return name end
  return nil
end

local function is_doc(line)
  return line:match("^%s*///") ~= nil
end

local function read_lines(path)
  local text = util.read_file(path)
  if not text then return nil end
  return vim.split(text, "\n", { plain = true })
end

local function write_lines(path, lines)
  util.write_file(path, table.concat(lines, "\n"))
end

--- [line] declaring [name], declaring its twin instead.
local function twin(line, name)
  local a, b = line:find("%f[%w_]fn%s+" .. vim.pesc(name) .. "%f[^%w_]")
  if not a then a, b = line:find("%f[%w_]const%s+" .. vim.pesc(name) .. "%f[^%w_]") end
  if not a then return line end
  local kw = line:sub(a, b):match("^(%a+)")
  return line:sub(1, a - 1) .. kw .. " " .. M.TWIN .. name .. line:sub(b + 1)
end

local function real(path)
  return vim.uv.fs_realpath(path)
end

local function normalize(path)
  return vim.fs.normalize(path)
end

local function under(path, dir)
  return path == dir or util.starts_with(path, dir .. "/")
end

local Outdated = {}
Outdated.__index = Outdated

--- [zig] is the zig to run (a version manager's shim is fine); copies are made in folder [home].
function M.new(zig, home, on_failure)
  return setmetatable({ zig = zig, home = home, on_failure = on_failure or function() end, envs = {}, failed = {},
    building = {} }, Outdated)
end

--- Inside async.run: the zig binary and lib folder used in [dir], as `zig env` reports them there.
function Outdated:env(dir)
  dir = dir or vim.uv.cwd()
  if self.envs[dir] ~= nil then return self.envs[dir] or nil end
  local r = async.system({ self.zig, "env" }, { cwd = dir, text = true, timeout = TIMEOUT_MS })
  local out = r.stdout or ""
  -- zig prints paths below its working directory as relative paths.
  local function absolute(p)
    p = p:gsub("\\\\", "\\")
    if not p:match("^/") then p = dir .. "/" .. p end
    return normalize(p)
  end
  local lib = out:match('%.lib_dir = "(.-)"')
  local env = false
  if lib then
    lib = absolute(lib)
    if vim.uv.fs_stat(lib .. "/std/std.zig") then
      local exe = out:match('%.zig_exe = "(.-)"')
      exe = exe and absolute(exe) or nil
      -- The real binary, not a version manager's shim: much faster for the many checks while building.
      if not (exe and vim.fn.executable(exe) == 1) then exe = self.zig end
      env = { exe = exe, lib = lib }
    end
  end
  self.envs[dir] = env
  return env or nil
end

function Outdated:target(env)
  return self.home .. "/" .. FORMAT .. "/" .. vim.fn.sha256(env.lib):sub(1, 16) .. "/lib"
end

--- Inside async.run: the patched lib folder for the zig that runs in [dir], if it is already built.
function Outdated:ready(dir)
  local env = self:env(dir)
  if not env then return nil end
  local target = self:target(env)
  if vim.uv.fs_stat(vim.fs.dirname(target) .. "/ready") then return target end
  return nil
end

--- Inside async.run: the patched lib folder for the zig that runs in [dir], built on first use; nil if
--- its lib can't be found or copied. One build at a time per copy: a second caller waits for the first.
function Outdated:lib(dir)
  local ready = self:ready(dir)
  if ready then return ready end
  local env = self:env(dir)
  if not env then return nil end
  local target = self:target(env)
  if self.failed[target] then return nil end
  while self.building[target] do
    async.await(function(cb) vim.defer_fn(cb, 200) end)
  end
  if vim.uv.fs_stat(vim.fs.dirname(target) .. "/ready") then return target end
  if self.failed[target] then return nil end
  self.building[target] = true
  local ok, err = pcall(self.build, self, env, target)
  self.building[target] = nil
  if not ok then
    -- Don't try again in this session; everything else still works without it.
    self.failed[target] = true
    self.on_failure("Couldn't prepare the outdated-code check for " .. env.lib .. ": " .. tostring(err))
    return nil
  end
  util.write_file(vim.fs.dirname(target) .. "/ready", env.lib)
  return target
end

--- Whether a copy is being built (for tests).
function Outdated:is_building()
  return next(self.building) ~= nil
end

function Outdated:build(env, target)
  vim.fn.mkdir(self.home, "p")
  -- Copies in an older format would be used no more; they hold no links outside themselves to follow.
  for name in vim.fs.dir(self.home) do
    if name ~= FORMAT then util.rm_rf(self.home .. "/" .. name) end
  end
  local temp = self.home .. "/building-" .. vim.fn.sha256(tostring(vim.uv.hrtime())):sub(1, 8)
  local ok, err = pcall(function()
    local lib = temp .. "/lib"
    vim.fn.mkdir(lib, "p")
    for name in vim.fs.dir(env.lib) do
      if name ~= "std" then assert(vim.uv.fs_symlink(env.lib .. "/" .. name, lib .. "/" .. name)) end
    end
    local r = async.system({ "cp", "-R", env.lib .. "/std", lib .. "/std" }, { text = true })
    if r.code ~= 0 then error("cp failed: " .. tostring(r.stderr), 0) end
    local files = {}
    for name, kind in vim.fs.dir(lib .. "/std", { depth = 20 }) do
      if kind == "file" and name:match("%.zig$") then files[#files + 1] = lib .. "/std/" .. name end
    end
    table.sort(files)
    for _, path in ipairs(files) do
      self:patch(path, env.exe)
    end
    vim.fn.mkdir(vim.fs.dirname(target), "p")
    util.rm_rf(target)
    assert(vim.uv.fs_rename(lib, target))
  end)
  util.rm_rf(temp)
  if not ok then error(err, 0) end
end

--- Whether [source] passes `zig ast-check`.
local function parses(exe, source)
  local r = async.system({ exe, "ast-check" }, { stdin = source, text = true, timeout = TIMEOUT_MS })
  return r.code == 0
end

--- Makes each deprecated `pub const` or `pub fn` in [path] fail when used, unless that would break the
--- file, and adds an unmarked twin right after it for std's own uses (redirect).
function Outdated:patch(path, exe)
  local text = util.read_file(path)
  if not text or not text:lower():find("deprecated", 1, true) then return end
  local lines = vim.split(text, "\n", { plain = true })
  local changed = false
  local i = 1
  while i <= #lines do
    if not is_doc(lines[i]) then
      i = i + 1
    else
      local j = i
      while j <= #lines and is_doc(lines[j]) do
        j = j + 1
      end
      local docs = {}
      for k = i, j - 1 do
        docs[#docs + 1] = util.trim(util.trim(lines[k]):sub(4))
      end
      local doc = util.trim(table.concat(docs, " "))
      local advanced = false
      if j <= #lines and DEPRECATED:test(doc) then
        local message = M.MARK .. doc:gsub("\\", "\\\\"):gsub('"', '\\"')
        local err = '@compileError("' .. message .. '")'
        local trial = vim.list_slice(lines, 1, #lines)
        local a, _, g = CONST:find(lines[j])
        local name = named(lines[j])
        local nxt = j + 1
        if a and name then
          trial[j] = g[1] .. err .. ";"
          table.insert(trial, j + 1, twin(lines[j], name))
          nxt = j + 2
        elseif FN:test(lines[j]) and name then
          -- `if (true)` keeps the rest of the body from being "unreachable code".
          local open
          for k = j, #lines do
            if util.ends_with(util.trim_end(lines[k]), "{") then
              open = k
              break
            end
          end
          local stop = functions.body_end(lines, j)
          if open and stop and stop >= open then
            trial[open] = lines[open] .. " if (true) " .. err .. ";"
            local copy = vim.list_slice(lines, j, stop)
            copy[1] = twin(copy[1], name)
            for k, l in ipairs(copy) do
              table.insert(trial, stop + k, l)
            end
            nxt = stop + 1 + #copy
          end
        end
        if nxt > j + 1 and parses(exe, table.concat(trial, "\n")) then
          lines = trial
          changed = true
          i = nxt
          advanced = true
        end
      end
      if not advanced then i = j + 1 end
    end
  end
  if changed then write_lines(path, lines) end
end

--- std itself uses the deprecated declaration marked at [declaration] ({ file, line, column }, a file
--- inside [lib], the copy): the first of [uses] that names it is pointed at the declaration's twin
--- instead. Only if none does (the name isn't on the line zig shows) is the declaration unmarked, for
--- every project.
function M.redirect(lib, declaration, uses)
  -- Only the copied std is ours to change: other folders of the copy link to zig's own, and other
  -- places zig reports may be the user's files (linked from the project mirror).
  local std = real(lib .. "/std")
  if not std then return end
  local lib_dir = normalize(lib)
  local function ours(file)
    local stat = vim.uv.fs_lstat(file)
    if not stat or stat.type ~= "file" then return false end
    local r = real(file)
    return r ~= nil and under(r, std) and under(normalize(file), lib_dir)
  end
  if not ours(declaration.file) then return end
  local decl_lines = read_lines(declaration.file)
  if not decl_lines or not decl_lines[declaration.line] then return end
  local name
  for k = declaration.line, 1, -1 do
    name = named(decl_lines[k])
    if name then break end
  end
  local whole = table.concat(decl_lines, "\n")
  local has_twin = name ~= nil and (whole:find("%f[%w_]fn%s+" .. vim.pesc(M.TWIN .. name) .. "%f[^%w_]")
    or whole:find("%f[%w_]const%s+" .. vim.pesc(M.TWIN .. name) .. "%f[^%w_]")) ~= nil
  if has_twin then
    for _, use in ipairs(uses) do
      if ours(use.file) then
        local lines = read_lines(use.file)
        local line = lines and lines[use.line]
        if line then
          -- The use of the name nearest zig's column (not glued to another name or an @).
          local best, best_d
          local init = 1
          while true do
            local a, b = line:find(vim.pesc(name), init)
            if not a then break end
            local before = a > 1 and line:sub(a - 1, a - 1) or ""
            local after = line:sub(b + 1, b + 1)
            if not before:match("[%w_@]") and not after:match("[%w_]") then
              local d = math.abs((a - 1) - (use.column - 1))
              if not best_d or d < best_d then best, best_d = a, d end
            end
            init = a + 1
          end
          if best then
            lines[use.line] = line:sub(1, best - 1) .. M.TWIN .. name .. line:sub(best + #name)
            write_lines(use.file, lines)
            return
          end
        end
      end
    end
  end
  -- Unmark it: the function's check goes, the constant gets its twin's value.
  local line = decl_lines[declaration.line]
  local new = line
  local a, b = MARKER:find(new)
  if a then
    local check = " if (true) " .. new:sub(a, b) .. ";"
    local at = new:find(check, 1, true)
    if at then new = new:sub(1, at - 1) .. new:sub(at + #check) end
  end
  if name then
    a, b = MARKER:find(new)
    if a then new = new:sub(1, a - 1) .. M.TWIN .. name .. new:sub(b + 1) end -- only a constant's value is still marked here
  end
  if not name or new == line then return end
  decl_lines[declaration.line] = new
  write_lines(declaration.file, decl_lines)
end

return M
