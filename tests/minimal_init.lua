vim.o.swapfile = false
vim.o.writebackup = false
vim.o.backup = false
vim.o.shadafile = "NONE"

local cwd = vim.fn.getcwd()
local mini_path = vim.env.MINI_PATH or "deps/mini.nvim"
if not vim.startswith(mini_path, "/") then
  mini_path = cwd .. "/" .. mini_path
end

-- Run against this checkout, the pinned mini.nvim, and Neovim's own runtime
-- only: the user's config, plugins, and site directory (with any Treesitter
-- parsers installed there) must not leak into the tests.
vim.opt.runtimepath = { cwd, mini_path, vim.env.VIMRUNTIME }
vim.opt.packpath = { vim.env.VIMRUNTIME }

vim.g.mapleader = " "
