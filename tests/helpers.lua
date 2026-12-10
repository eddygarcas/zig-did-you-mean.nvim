local async = require("zig-did-you-mean.async")
local M = {}

M.root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
M.fixtures = M.root .. "/tests/fixtures"
M.zig = vim.env.ZIG or vim.fn.exepath("zig")

function M.eq(expected, actual, msg)
  if not vim.deep_equal(expected, actual) then
    error((msg and msg .. ": " or "") .. "expected " .. vim.inspect(expected) .. "\n     got " .. vim.inspect(actual), 2)
  end
end

function M.ok(cond, msg)
  if not cond then error(msg or "assertion failed", 2) end
end

function M.has(haystack, needle, msg)
  if not tostring(haystack):find(needle, 1, true) then
    error((msg and msg .. ": " or "") .. vim.inspect(needle) .. " not in:\n" .. tostring(haystack), 2)
  end
end

--- Runs [fn] in async.run and waits for it (the main loop keeps running).
function M.await(fn, timeout)
  local done, err, results = false, nil, nil
  async.run(fn, function(e, ...)
    err, results, done = e, { ... }, true
  end)
  if not vim.wait(timeout or 120000, function() return done end, 20) then error("timed out", 2) end
  if err then error(err, 2) end
  return unpack(results)
end

local outdated_lib
--- The outdated-std copy the plugin uses (in Neovim's cache folder, in the test home), built on first
--- use and kept between runs.
function M.outdated_lib()
  if not outdated_lib then
    local outdated = require("zig-did-you-mean.outdated")
    local std = outdated.new(M.zig, vim.fn.stdpath("cache") .. "/zig-did-you-mean/outdated-std", function(problem)
      error(problem)
    end)
    outdated_lib = M.await(function() return std:lib() end, 900000)
    M.ok(outdated_lib, "the std copy was built")
  end
  return outdated_lib
end

function M.read(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

--- A fixture's code without the part hidden from the model.
function M.fixture(path)
  local text = M.read(path)
  local cut = text:find("// ---- hidden from the model\n", 1, true)
  if cut then return text:sub(1, cut - 1), text:sub(cut + #"// ---- hidden from the model\n") end
  return text, nil
end

function M.ls(dir)
  local out = {}
  for name in vim.fs.dir(dir) do
    out[#out + 1] = name
  end
  table.sort(out)
  return out
end

return M
