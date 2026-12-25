vim.g.mapleader = " "
vim.g.maplocalleader = " "
vim.o.termguicolors = true

local gh = function(repo) return { src = "https://github.com/" .. repo } end
vim.pack.add({
  { src = "https://github.com/catppuccin/nvim", name = "catppuccin" },
  gh("junegunn/vim-easy-align"),
  gh("junegunn/fzf"),
  gh("junegunn/fzf.vim"),
  gh("nanotee/zoxide.vim"),
  gh("nvim-lua/plenary.nvim"),
  gh("kdheepak/lazygit.nvim"),
  gh("mikavilpas/yazi.nvim"),
  gh("prettier/vim-prettier"),
}, { confirm = false })

pcall(vim.cmd.colorscheme, "catppuccin-mocha")

local ok, yazi = pcall(require, "yazi")
if ok then yazi.setup({}) end
vim.keymap.set("n", "<leader>gg", "<cmd>LazyGit<cr>", { desc = "LazyGit" })
vim.keymap.set("n", "<leader>-", "<cmd>Yazi<cr>", { desc = "Yazi (current file)" })
