-- The current way for code that works (IdiomsTest.kt). Each file in tests/fixtures/idioms starts with
-- `// expect: <line> => <rewrite>` or `// expect: nothing`. The rewrite must keep the file compiling,
-- and the hidden test must pass before and after it.
local h = require("tests.helpers")
local util = require("zig-did-you-mean.util")
local zigc = require("zig-did-you-mean.zig")
local async = require("zig-did-you-mean.async")
local idioms = require("zig-did-you-mean.idioms")
local working = require("zig-did-you-mean.working")

--- Whether `zig test` passes on [source].
local function passes(source)
  local dir = util.temp_dir("idiom")
  local file = dir .. "/t.zig"
  util.write_file(file, source)
  local r = async.system({ h.zig, "test", file, "--cache-dir", dir .. "/c" }, { text = true, timeout = 120000 })
  util.rm_rf(dir)
  return r.code == 0
end

return {
  examples = function()
    local zig = zigc.new(h.zig, nil, h.outdated_lib())
    local problems = {}
    for _, name in ipairs(h.ls(h.fixtures .. "/idioms")) do
      local text = h.read(h.fixtures .. "/idioms/" .. name)
      local cut = text:find("// ---- hidden\n", 1, true)
      local source, hidden = text:sub(1, cut - 1), text:sub(cut + #"// ---- hidden\n")
      local expect = util.lines(source)[1]:gsub("^// expect: ", "")
      local problem = h.await(function()
        if not passes(source .. hidden) then return name .. ": the original doesn't pass its test" end
        local check = zig:check(source)
        local lines = util.lines(source)
        local accepted = {}
        for _, m in ipairs(idioms.find(lines)) do
          local ok, rewrite = pcall(working.verify, zig, source, check, m, nil, function() return false end)
          if not ok then error(rewrite, 0) end
          if rewrite then accepted[#accepted + 1] = { m, rewrite } end
        end
        local got = table.concat(util.map(accepted, function(a) return util.trim(a[1].original) .. " => " .. util.trim(a[2]) end), ", ")
        if got == "" then got = "nothing" end
        if got ~= expect then return name .. ": expected " .. expect .. ", got " .. got end
        if #accepted == 0 then return nil end
        local m, rewrite = accepted[1][1], accepted[1][2]
        local rewritten = vim.list_slice(lines, 1, #lines)
        rewritten[m.line] = rewrite
        if not passes(table.concat(rewritten, "\n") .. hidden) then return name .. ": the rewrite changes what the code does" end
        return nil
      end, 300000)
      if problem then problems[#problems + 1] = problem end
    end
    h.eq({}, problems)
  end,

  indentation_and_comments_are_kept = function()
    local found = idioms.find({ "        for (&buf) |*b| b.* = 0; // clear" })
    h.eq(1, #found)
    h.eq("        @memset(&buf, 0); // clear", found[1].candidates[1])
  end,
}
