-- Zig Did You Mean for Neovim: a learning plugin for Ruby developers new to Zig.
local config = require("zig-did-you-mean.config")

local M = {}

local function attach(bufnr)
  if vim.bo[bufnr].buftype ~= "" then return end
  require("zig-did-you-mean.server").start(bufnr)
end

local function command(opts)
  local learning = require("zig-did-you-mean.learning")
  local sub = opts.fargs[1] or "progress"
  if sub == "progress" then
    local p = learning.progress()
    local rows = {}
    for id, n in pairs(p.fixed_alone) do
      if n > 0 then rows[#rows + 1] = ("  %s: fixed on your own %d time%s"):format(id, n, n == 1 and "" or "s") end
    end
    table.sort(rows)
    vim.notify(("Ideas learned: %d\n%s"):format(p:learned(), table.concat(rows, "\n")), vim.log.levels.INFO,
      { title = "Zig did you mean" })
  elseif sub == "reset" then
    learning.progress():reset()
    learning.forget()
    vim.notify("Learning progress cleared: every idea gets full help again.", vim.log.levels.INFO, { title = "Zig did you mean" })
  elseif sub == "last" then
    local shown = require("zig-did-you-mean.ui").shown
    if #shown > 0 then require("zig-did-you-mean.ui").show(shown[#shown]) end
  else
    vim.notify("ZigDidYouMean: progress | reset | last", vim.log.levels.WARN)
  end
end

--- Sets the options (see config.lua) and attaches to Zig buffers.
function M.setup(opts)
  config.set(opts)
  local group = vim.api.nvim_create_augroup("zig-did-you-mean", { clear = true })
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = "zig",
    callback = function(ev)
      attach(ev.buf)
    end,
  })
  vim.api.nvim_create_user_command("ZigDidYouMean", command, {
    nargs = "?",
    complete = function()
      return { "progress", "reset", "last" }
    end,
    desc = "Zig did you mean: learning progress, reset, or the last hint again",
  })
  -- Zig buffers already open (lazy-loading on ft=zig sets up after the first one's FileType).
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "zig" then attach(buf) end
  end
end

return M
