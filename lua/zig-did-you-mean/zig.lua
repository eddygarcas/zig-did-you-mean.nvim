-- Checking a file with zig, and running its tests (a port of ZigCompiler.kt). With a copy of std that
-- marks deprecated declarations (outdated.lua), code that compiles is also checked for outdated uses.
-- All of it runs as processes inside async.run: nothing here blocks the editor.
local util = require("zig-did-you-mean.util")
local async = require("zig-did-you-mean.async")
local outdated = require("zig-did-you-mean.outdated")

local M = {}

--- How far zig got: it stops at the first stage that fails, so errors of a later stage are hidden.
M.Stage = { PARSE = 1, AST = 2, TYPES = 3, OUTDATED = 4, CLEAN = 5 }

local OWN = "<stdin>"
local UNRESOLVED = { "no module named", "unable to load", "outside module path" }
local STRING_DIFF_LINES = 16
local FAILURE_LINE = { "...FAIL", "...expected", "expected ", "error:", "panic:", "leaked", "FAIL (" }
local TIMEOUT_MS = 20000

local CHECK_CALLS = { -- longest first, as in the original
  { "expectEqualStrings", "zdymEqualStrings" },
  { "expectEqual", "zdymEqual" },
  { "expect", "zdymExpect" },
}
local CHECK_HELPERS = [[


fn zdymEqual(src: @import("std").builtin.SourceLocation, expected: anytype, actual: anytype) !void {
    const ok = @import("std").meta.eql(@as(@TypeOf(actual), expected), actual);
    @import("std").debug.print("zdym {d} {s} {any}\n", .{ src.line, if (ok) "ok" else "got", actual });
}
fn zdymEqualStrings(src: @import("std").builtin.SourceLocation, expected: []const u8, actual: []const u8) !void {
    const ok = @import("std").mem.eql(u8, expected, actual);
    @import("std").debug.print("zdym {d} {s} \"{f}\"\n", .{ src.line, if (ok) "ok" else "got", @import("std").zig.fmtString(actual) });
}
fn zdymExpect(src: @import("std").builtin.SourceLocation, ok: bool) !void {
    @import("std").debug.print("zdym {d} {s} false\n", .{ src.line, if (ok) "ok" else "got" });
}
]]

local Compiler = {}
Compiler.__index = Compiler

--- [zig] is the zig to run; [file] the absolute path the checked source lives at, if any (its content
--- there is ignored: the buffer's text is checked, saved or not). With [lib], a built copy of zig's lib
--- folder from outdated.lua, code that compiles is also checked for deprecated std declarations.
function M.new(zig, file, lib)
  return setmetatable({ zig = zig, file = file, outdated = lib }, Compiler)
end

function Compiler:dir()
  if self.file then return vim.fs.dirname(self.file) end
  return vim.uv.cwd()
end

--- Runs zig with [args]: what it printed to stderr (or stdout with capture = "stdout").
function Compiler:run(stdin, args, capture, cwd)
  local cmd = { self.zig }
  vim.list_extend(cmd, args)
  local result = async.system(cmd, { stdin = stdin, cwd = cwd or self:dir(), timeout = TIMEOUT_MS, text = true })
  if result.code == -1 and result.stderr and result.stderr:find("ENOENT") then
    error("can't run zig (" .. self.zig .. "): " .. result.stderr, 0)
  end
  if capture == "stdout" then return result.stdout or "" end
  return result.stderr or ""
end

local versions = {}
--- `zig version`, once per zig.
function Compiler:version()
  local key = self.zig .. "\n" .. self:dir()
  if versions[key] == nil then versions[key] = util.trim(self:run("", { "version" }, "stdout")) end
  return versions[key]
end

local lib_dirs = {}
--- The lib folder of this zig (version managers pick the zig per project).
function Compiler:lib_dir()
  local key = self.zig .. "\n" .. self:dir()
  if lib_dirs[key] == nil then
    local output = self:run("", { "env" }, "stdout")
    local dir = output:match('%.lib_dir = "(.-)"')
    if dir and not dir:match("^/") then dir = self:dir() .. "/" .. dir end
    lib_dirs[key] = dir or false
  end
  return lib_dirs[key] or nil
end

function Compiler:std_dir()
  local lib = self:lib_dir()
  if lib and vim.fn.isdirectory(lib .. "/std") == 1 then return lib .. "/std" end
  return nil
end

--- The Zig language reference for this zig's version, on ziglang.org.
function Compiler:langref()
  local v = self:version()
  if v == "" then return nil end
  return "https://ziglang.org/documentation/" .. v .. "/"
end

--- Errors in zig's [output] for the checked file (`<stdin>:line:col`). Errors reported inside std
--- (bad print arguments, say) are traced back to the line of this file that caused them; a note
--- pointing into std keeps that place, for StdApi.
function M.errors(output)
  local found = {}
  local elsewhere
  for _, text in ipairs(util.lines(output)) do
    local own_line = tonumber(text:match("<stdin>:(%d+):%d+"))
    local at = text:find(": error: ", 1, true)
    local message = at and text:sub(at + #": error: ") or ""
    local note_at = text:find(": note: ", 1, true)
    local hint = note_at and text:sub(note_at + #": note: ") or ""
    if hint ~= "" then
      local path, line = text:sub(1, note_at - 1):match("/std/(%S+%.zig):(%d+):%d+$")
      if path then hint = hint .. " [std/" .. path .. ":" .. line .. "]" end
    end
    if message ~= "" then
      elsewhere = (own_line == nil and text:sub(1, at - 1):find("/std/", 1, true)) and message or nil
      if own_line then found[#found + 1] = { line = own_line, message = message, hints = {} } end
    elseif hint ~= "" then
      if elsewhere == nil and #found > 0 then table.insert(found[#found].hints, hint) end
    elseif own_line and elsewhere then
      found[#found + 1] = { line = own_line, message = elsewhere, hints = {} }
      elsewhere = nil
    end
  end
  return found
end

--- The folder the project starts at (the nearest with a build.zig), and the file's path from there.
function Compiler:project()
  if not self.file then return nil, "check.zig" end
  local dir = vim.fs.dirname(self.file)
  local root = dir
  local d = dir
  while d do
    if vim.uv.fs_stat(d .. "/build.zig") then
      root = d
      break
    end
    local parent = vim.fs.dirname(d)
    if parent == d then break end
    d = parent
  end
  local path = self.file:sub(#root + 2)
  return root, path
end

--- Links every entry of [from] into [to], except the folders and file on [parts] (the checked file's path).
local function mirror(from, to, parts, i)
  vim.fn.mkdir(to, "p")
  local dir = vim.uv.fs_scandir(from)
  if dir then
    while true do
      local name = vim.uv.fs_scandir_next(dir)
      if not name then break end
      if name ~= parts[i] then vim.uv.fs_symlink(from .. "/" .. name, to .. "/" .. name) end
    end
  end
  if i < #parts then mirror(from .. "/" .. parts[i], to .. "/" .. parts[i], parts, i + 1) end
end

--- A temporary folder mirroring the project with links, with [source] in place of this file; nothing
--- is written to the project itself. Returns the folder and the file's path in it.
function Compiler:mirror(source)
  local root, path = self:project()
  local temp = util.temp_dir("zigdym")
  if root then mirror(root, temp .. "/p", vim.split(path, "/", { plain = true }), 1) end
  local target = temp .. "/p/" .. path
  vim.fn.mkdir(vim.fs.dirname(target), "p")
  util.write_file(target, source)
  return temp, target, path
end

local RESTORE_ROUNDS = 40
local FUNCTION_MARK = 'if (true) @compileError("' .. outdated.MARK

--- [path] (as zig printed it, maybe relative to [dir]) made absolute and normal.
local function absolute(path, dir)
  if not path:match("^/") then path = dir .. "/" .. path end
  return vim.fs.normalize(path)
end

local function under(path, dir)
  return path == dir or util.starts_with(path, dir .. "/")
end

--- Sorts the deprecation errors in [output]: a use in the user's own file is kept (its trace starts
--- there); a use inside std that gets in the way is pointed at the declaration's unmarked twin in the
--- copy, after which the caller runs again ("restored"); any other use (inside std, or in other project
--- files) is dropped. Returns the output kept and whether something was restored.
function Compiler:deprecations(output, lib, mirror_dir)
  local dir = self:dir()
  lib = vim.fs.normalize(lib)
  local mirror = vim.fs.normalize(mirror_dir)
  local blocks = {}
  for _, line in ipairs(util.lines(output)) do
    if line:match("^%S.-:%d+:%d+: error: ") or #blocks == 0 then
      blocks[#blocks + 1] = { line }
    else
      table.insert(blocks[#blocks], line)
    end
  end
  local kept, restored = {}, false
  for _, block in ipairs(blocks) do
    local file, line = block[1]:match("^(.-):(%d+):%d+: error: " .. util.pesc(outdated.MARK))
    if not file then
      vim.list_extend(kept, block)
    else
      local frames = {}
      for _, l in ipairs(block) do
        local frame = l:match("^%s+%S.-: (%S.*:%d+:%d+)$")
        if frame then frames[#frames + 1] = frame end
      end
      local first = frames[1]
      if first then
        local function path_of(frame) return frame:match("^(.*):%d+:%d+$") end
        local function in_lib(frame)
          return not frame:find(OWN, 1, true) and under(absolute(path_of(frame), dir), lib)
        end
        local function is_user(frame)
          return frame:find(OWN, 1, true) ~= nil or under(absolute(path_of(frame), dir), mirror)
        end
        local function marks_function()
          return util.any(block, function(l) return l:find(FUNCTION_MARK, 1, true) ~= nil end)
        end
        if first:find(OWN, 1, true) then
          vim.list_extend(kept, block)
        -- A failing constant breaks whatever depends on it (std.Options, say), even off the user's
        -- path; a failing function body only fails that function, so it is kept unless on the path.
        elseif in_lib(first) and (not marks_function() or util.any(frames, is_user)) then
          -- Where std uses it: a comptime call's note, else the first reference.
          local places = {}
          for _, l in ipairs(block) do
            local note = l:match("^(%S.*:%d+:%d+): note: ")
            if note then places[#places + 1] = note end
          end
          vim.list_extend(places, frames)
          local uses = {}
          for _, place in ipairs(places) do
            local p, ln, col = place:match("^(.*):(%d+):(%d+)$")
            if p then uses[#uses + 1] = { file = absolute(p, dir), line = tonumber(ln), column = tonumber(col) } end
          end
          outdated.redirect(lib, { file = absolute(file, dir), line = tonumber(line), column = 1 }, uses)
          restored = true
        end
      end
    end
  end
  return table.concat(kept, "\n"), restored
end

--- Type-checks the unsaved [source] among its project's other files; with [lib] (the outdated-std
--- copy), against it, with a longer trace.
function Compiler:type_check(source, lib)
  local temp, _, path = self:mirror(source)
  local ok, result = pcall(function()
    -- Zig only analyses code that is referenced, so reference every public declaration.
    local main = temp .. "/root.zig"
    util.write_file(main, 'test { @import("std").testing.refAllDecls(@import("p/' .. path .. '")); }\n')
    local args = { "test", "-fno-emit-bin", "--test-no-exec", "--cache-dir", temp .. "/cache" }
    for _ = 1, RESTORE_ROUNDS do
      local run_args = vim.list_slice(args, 1, #args)
      if lib then
        -- A long trace shows whether a deprecated use inside std lies on the path from the user's code.
        vim.list_extend(run_args, { "-freference-trace=40", "--zig-lib-dir", lib, main })
      else
        vim.list_extend(run_args, { "-freference-trace=10", main })
      end
      local output = self:run("", run_args)
      -- Packages from build.zig.zon aren't known here, so errors could be false alarms.
      for _, u in ipairs(UNRESOLVED) do
        if output:find(u, 1, true) then return "" end
      end
      output = output:gsub("\\", "/")
      local name = vim.fs.basename(temp)
      local own = output:gsub(util.pesc(name .. "/p/" .. path .. ":"), function() return OWN .. ":" end)
      if not lib then return own end
      local kept, restored = self:deprecations(own, lib, temp .. "/p")
      if not restored then return kept end
    end
    return "" -- std kept needing repairs: report nothing rather than something wrong
  end)
  util.rm_rf(temp)
  if not ok then error(result, 0) end
  return result
end

--- How far zig gets with [source] and the errors where it stopped: { stage, errors }.
function Compiler:check(source)
  local errors = M.errors(self:run(source, { "fmt", "--stdin" }))
  if #errors > 0 then return { stage = M.Stage.PARSE, errors = errors } end
  errors = M.errors(self:run(source, { "ast-check" }))
  if #errors > 0 then return { stage = M.Stage.AST, errors = errors } end
  if self.outdated then
    local old, types = {}, {}
    for _, e in ipairs(M.errors(self:type_check(source, self.outdated))) do
      if util.starts_with(e.message, outdated.MARK) then
        e.message = e.message:sub(#outdated.MARK + 1)
        old[#old + 1] = e
      else
        types[#types + 1] = e
      end
    end
    -- Type errors are confirmed with the real std, in case the copy caused them.
    if #types == 0 then
      if #old == 0 then return { stage = M.Stage.CLEAN, errors = {} } end
      return { stage = M.Stage.OUTDATED, errors = old }
    end
  end
  errors = M.errors(self:type_check(source))
  if #errors > 0 then return { stage = M.Stage.TYPES, errors = errors } end
  return { stage = M.Stage.CLEAN, errors = {} }
end

--- The errors zig finds compiling the tests named [names] (a name or a list) of [source] (with the
--- project's other files beside it), without running them: whether tests are right for what they call.
function Compiler:compile_test(source, names)
  local temp, target, path = self:mirror(source)
  local ok, result = pcall(function()
    local args = { "test", target, "-fno-emit-bin", "--test-no-exec", "--cache-dir", temp .. "/cache" }
    for _, name in ipairs(type(names) == "table" and names or { names }) do
      vim.list_extend(args, { "--test-filter", name })
    end
    local output = self:run("", args)
    -- zig names the file from its working folder or in full: either way it ends in <temp>/p/<path>.
    local tail = vim.fs.basename(temp) .. "/p/" .. path .. ":"
    output = output:gsub("\\", "/"):gsub("[^%s:]*" .. util.pesc(tail), function() return OWN .. ":" end)
    return M.errors(output)
  end)
  util.rm_rf(temp)
  if not ok then error(result, 0) end
  return result
end

--- [code] as `zig fmt` lays it out, or nil if it doesn't parse.
function Compiler:format(code)
  local out = self:run(code, { "fmt", "--stdin" }, "stdout")
  if util.is_blank(out) then return nil end
  return out
end

--- An error's identity, as Kotlin's data class equality: line, message and notes (not the column).
local function same(e)
  return e.line .. "\0" .. e.message .. "\0" .. table.concat(e.hints or {}, "\0")
end

local CAUSED_BY_FIX = { "undeclared identifier", "unused", "never mutated" }
local PROBE = "zigdym-probe"

--- Lines (1-based) of the function holding [line], and of a block that opens on it: { first, last }.
local function scope(lines, line)
  local functions = require("zig-did-you-mean.functions")
  local first, last
  local f = functions.at(lines, line)
  if f then first, last = f.start, f.stop end
  local stop = functions.body_end(lines, line)
  if stop then
    first = math.min(first or line, line)
    last = math.max(last or stop, stop)
  end
  if not first then return nil end
  return { first, last }
end

--- True if replacing [line] (which read [original]) turned [before] into [after] without breaking
--- anything. Errors elsewhere are fine if they were already there, or were hidden by the old error,
--- unless they are the kind a fix causes by renaming or dropping a name from the replaced line, such as
--- "use of undeclared identifier 'x'". A hidden mistake that merely mentions the name, like a variable
--- shadowing a parameter of the same name, doesn't count against the fix. [fixed] is the new source.
function M.is_fixed(before, after, line, original, fixed)
  if after.stage < before.stage then return false end
  for _, e in ipairs(after.errors) do
    if e.line == line then return false end
  end
  local names = {}
  for name in original:gmatch("[%a_][%w_]*") do
    names[#names + 1] = "'" .. name .. "'"
  end
  -- The function or block the line is in: a syntax error there is the fix's own leftover
  -- (`return match n {` made an `if`, with the old arms still below).
  local range = fixed and scope(util.lines(fixed), line) or nil
  local old = {}
  for _, e in ipairs(before.errors) do
    old[same(e)] = true
  end
  for _, e in ipairs(after.errors) do
    if not old[same(e)] then
      -- zig fmt reports only the first syntax error, so syntax errors further down were hidden too.
      local was_hidden = after.stage > before.stage
        or (after.stage == M.Stage.PARSE and e.line > line and (range == nil or e.line < range[1] or e.line > range[2]))
      local mentions = util.any(names, function(n) return e.message:find(n, 1, true) ~= nil end)
      local caused = util.any(CAUSED_BY_FIX, function(c) return e.message:find(c, 1, true) ~= nil end)
      if not (was_hidden and (not mentions or not caused)) then return false end
    end
  end
  return true
end

--- True if rewriting the function on lines [start]..[old_end] (now [start]..[new_end]) fixed [before]:
--- no error is left in it, and no error appears elsewhere that wasn't there before, unless it was
--- hidden by a stage that now passes.
function M.is_function_fixed(before, after, start, old_end, new_end)
  if after.stage < before.stage then return false end
  for _, e in ipairs(after.errors) do
    if e.line >= start and e.line <= new_end then return false end
  end
  if after.stage > before.stage then return true end
  local shift = new_end - old_end
  local old = {}
  for _, e in ipairs(before.errors) do
    if e.line < start or e.line > old_end then
      local moved = vim.deepcopy(e)
      if e.line > old_end then moved.line = e.line + shift end
      old[same(moved)] = true
    end
  end
  for _, e in ipairs(after.errors) do
    if not old[same(e)] then return false end
  end
  return true
end

--- True if a rewrite of working code left it working: no new errors (or outdated uses) appeared.
function M.keeps_working(before, after)
  if after.stage < before.stage then return false end
  local old = {}
  for _, e in ipairs(before.errors) do
    old[same(e)] = true
  end
  for _, e in ipairs(after.errors) do
    if not old[same(e)] then return false end
  end
  return true
end

local function probed(source, line)
  local lines = util.lines(source)
  table.insert(lines, line, util.indent_of(lines[line]) .. 'if (true) @compileError("' .. PROBE .. '");')
  return table.concat(lines, "\n")
end

--- True if zig analyses [line] (1-based) of [source]: zig skips code nothing uses, and a rewrite there
--- would "compile" without being checked at all. A statement that fails to compile is put right before
--- the line; it only fails if that spot is analysed (and is a statement, inside a function body).
function Compiler:analyses(source, line)
  return util.any(self:check(probed(source, line)).errors, function(e) return e.message == PROBE end)
end

--- False only if zig surely skips [line] of [source], whose check is [base]: the probe went in and
--- nothing reacted. Where a statement can't go (a switch arm, before @branchHint) it can't tell: true.
function Compiler:may_analyse(source, line, base)
  local result = self:check(probed(source, line))
  return util.any(result.errors, function(e) return e.message == PROBE end) or result.stage < base.stage
end

local function test_cache()
  return vim.fn.stdpath("cache") .. "/zig-did-you-mean/test-cache" -- std's test runner, built once
end

local function filters(names)
  local out = {}
  for _, n in ipairs(names) do
    vim.list_extend(out, { "--test-filter", n })
  end
  return out
end

--- Runs the tests named [names] of [source] (this file's text, maybe not saved), with the project's
--- other files beside it: { passed, failures }. Passed only if at least one test ran and all passed;
--- otherwise what zig printed about the failures, and each check with what the code gave.
function Compiler:run_tests(source, names)
  local temp, target = self:mirror(source)
  local ok, result = pcall(function()
    local cache = test_cache()
    local args = { "test", target, "--cache-dir", cache }
    vim.list_extend(args, filters(names))
    local output = self:run("", args)
    local count = tonumber(output:match("All (%d+) tests passed"))
    local passed = count ~= nil and count > 0
    local lines = util.lines(output)
    -- expectEqualStrings prints the expected and the found string, each over its own lines.
    local strings = {}
    for start, line in ipairs(lines) do
      if line:find("expected this output", 1, true) then
        local taken = 0
        for i = start, #lines do
          local l = lines[i]
          if util.starts_with(l, "FAIL (") or l:match("^=+$") or taken >= STRING_DIFF_LINES then break end
          strings[l] = true
          taken = taken + 1
        end
      end
    end
    local failures, seen = {}, {}
    local function add(s)
      if s and not seen[s] then
        seen[s] = true
        failures[#failures + 1] = s
      end
    end
    for i, line in ipairs(lines) do
      if util.starts_with(line, "error: the following test command") then
        -- not about the code
      elseif strings[line] then
        local s = util.trim_end(line:gsub("\226\144\131", ""))
        if not util.is_blank(s) then add(s) end
      elseif util.any(FAILURE_LINE, function(f) return line:find(f, 1, true) ~= nil end) then
        add(util.trim(line))
      elseif line:find(target, 1, true) and line:find(" in ", 1, true) then
        if lines[i + 1] then add("at: " .. util.trim(lines[i + 1])) end
      end
    end
    local text = table.concat(vim.list_slice(failures, 1, 12 + STRING_DIFF_LINES), "\n")
    if passed then return { passed = true, failures = "" } end
    local okc, checks = pcall(self.each_check, self, source, target, cache, names)
    if text == "" then text = "The tests didn't finish (an endless loop?)." end
    if okc and checks then text = text .. "\n" .. checks end
    return { passed = false, failures = text }
  end)
  util.rm_rf(temp)
  if not ok then error(result, 0) end
  return result
end

--- Every check of the tests with what the code gave, not only the first that failed: zig's run stops
--- there, and a model fixing that one case breaks another it never saw. The checks are run again with
--- std.testing's expect functions replaced by ones that print and go on.
function Compiler:each_check(source, target, cache, names)
  -- std.testing by any name: `const t = std.testing;` makes `t.expectEqual(` a check too.
  local prefixes = { "std.testing.", '@import("std").testing.' }
  for alias in source:gmatch("const%s+([%a_][%w_]*)%s*=%s*std%.testing%s*;") do
    prefixes[#prefixes + 1] = alias .. "."
  end
  for alias in source:gmatch('const%s+([%a_][%w_]*)%s*=%s*@import%("std"%)%.testing%s*;') do
    prefixes[#prefixes + 1] = alias .. "."
  end
  prefixes = util.unique(prefixes)
  local instrumented = source
  local any = false
  for _, prefix in ipairs(prefixes) do
    for _, call in ipairs(CHECK_CALLS) do
      local needle = prefix .. call[1] .. "("
      local out, i = {}, 1
      while true do
        local a, b = instrumented:find(needle, i, true)
        if not a then break end
        local before = a > 1 and instrumented:sub(a - 1, a - 1) or ""
        if before:match("[%w_.]") then
          out[#out + 1] = instrumented:sub(i, b)
        else
          out[#out + 1] = instrumented:sub(i, a - 1) .. call[2] .. "(@src(), "
          any = true
        end
        i = b + 1
      end
      out[#out + 1] = instrumented:sub(i)
      instrumented = table.concat(out)
    end
  end
  if not any then return nil end
  util.write_file(target, instrumented .. CHECK_HELPERS)
  local args = { "test", target, "--cache-dir", cache }
  vim.list_extend(args, filters(names))
  local output = self:run("", args)
  local lines = util.lines(source)
  local rows = {}
  for _, line in ipairs(util.lines(output)) do
    local n, kind, rest = line:match("zdym (%d+) (%a+) (.*)$")
    if n and (kind == "ok" or kind == "got") then
      local code = util.trim(lines[tonumber(n)] or "")
      if kind == "ok" then
        rows[#rows + 1] = "  passes: " .. code
      else
        rows[#rows + 1] = "  FAILS:  " .. code .. "  -> your code gave " .. rest
      end
    end
  end
  if #rows > 1 and util.any(rows, function(r) return r:find("FAILS", 1, true) ~= nil end) then
    return "Each check, with what your code gave:\n" .. table.concat(rows, "\n")
  end
  return nil
end

return M
