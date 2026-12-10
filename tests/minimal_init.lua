-- Headless test setup: only this plugin on the runtimepath, nothing from the user's config.
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.runtimepath = { vim.env.VIMRUNTIME, root }
vim.opt.packpath = { vim.env.VIMRUNTIME }
vim.go.loadplugins = false
package.path = root .. "/?.lua;" .. root .. "/?/init.lua;" .. package.path
vim.opt.swapfile = false
vim.opt.shadafile = "NONE"
