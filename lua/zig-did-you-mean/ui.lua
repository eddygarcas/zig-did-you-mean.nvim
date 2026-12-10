-- Hints, ideas and goal steps are shown in a floating window at the cursor, as Markdown.
local M = {}

--- Everything shown, latest last (for tests and :ZigDidYouMean last).
M.shown = {}

--- Shows [markdown] in a float at the cursor; [bufnr], if given, only when that buffer is current.
function M.show(markdown, bufnr)
  M.shown[#M.shown + 1] = markdown
  vim.schedule(function()
    if bufnr and vim.api.nvim_get_current_buf() ~= bufnr then
      vim.notify(markdown, vim.log.levels.INFO, { title = "Zig did you mean" })
      return
    end
    local lines = vim.split(markdown, "\n", { plain = true })
    -- focus = false: a new step replaces the float of the last one instead of jumping into it.
    vim.lsp.util.open_floating_preview(lines, "markdown", {
      border = "rounded",
      focus = false,
      focus_id = "zig-did-you-mean",
      max_width = math.min(88, vim.o.columns - 4),
      wrap = true,
      close_events = { "CursorMoved", "CursorMovedI", "InsertCharPre", "BufLeave" },
    })
  end)
end

function M.notify(text, level)
  vim.schedule(function()
    vim.notify(text, level or vim.log.levels.INFO, { title = "Zig did you mean" })
  end)
end

return M
