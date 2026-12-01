-- Minimal config used to record the README images: nvim -u assets/demo/init.lua <file>
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
vim.opt.rtp:prepend(root)
local lazy = vim.fn.stdpath("data") .. "/lazy"
for _, p in ipairs({ "tokyonight.nvim", "nvim-web-devicons" }) do
  if vim.uv.fs_stat(lazy .. "/" .. p) then
    vim.opt.rtp:prepend(lazy .. "/" .. p)
  end
end
vim.g.have_nerd_font = true
vim.o.swapfile = false
vim.o.termguicolors = true
vim.o.number = false
vim.o.signcolumn = "no"
vim.o.laststatus = 0
vim.o.ruler = false
vim.o.showmode = false
vim.o.showcmd = false
vim.o.cmdheight = 1
vim.o.wrap = true
vim.o.linebreak = true
vim.o.shortmess = vim.o.shortmess .. "IF"
vim.o.fillchars = "eob: "
vim.o.cursorline = true
pcall(vim.cmd.colorscheme, "tokyonight-night")
require("md-render").setup({})
