-- Runs tests/spec/*_spec.lua (or those named in $SPEC); exits non-zero if any test fails.
local h = require("tests.helpers")
local only = vim.env.SPEC
local files = {}
for _, name in ipairs(h.ls(h.root .. "/tests/spec")) do
  if name:match("_spec%.lua$") and (not only or name:find(only, 1, true)) then files[#files + 1] = name end
end
local passed, failed = 0, {}
for _, file in ipairs(files) do
  local spec = dofile(h.root .. "/tests/spec/" .. file)
  local names = vim.tbl_keys(spec)
  table.sort(names)
  for _, name in ipairs(names) do
    if not vim.env.TEST or name:find(vim.env.TEST, 1, true) then
      local start = vim.uv.hrtime()
      local ok, err = xpcall(spec[name], debug.traceback)
      local ms = math.floor((vim.uv.hrtime() - start) / 1e6)
      if ok then
        passed = passed + 1
        io.stdout:write(("  ok    %s: %s (%d ms)\n"):format(file, name, ms))
      else
        failed[#failed + 1] = file .. ": " .. name
        io.stdout:write(("  FAIL  %s: %s\n%s\n"):format(file, name, err))
      end
    end
  end
end
io.stdout:write(("\n%d passed, %d failed\n"):format(passed, #failed))
for _, f in ipairs(failed) do
  io.stdout:write("  failed: " .. f .. "\n")
end
vim.cmd(#failed == 0 and "qa!" or "cq!")
