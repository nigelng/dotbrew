vim.g.mapleader = " "
vim.g.maplocalleader = " "
vim.o.termguicolors = true

if vim.pack then
  local gh = function(repo, version)
    return { src = "https://github.com/" .. repo, version = version }
  end
  vim.pack.add({
    { src = "https://github.com/catppuccin/nvim", name = "catppuccin", version = "0fc09c2756ba025daca0ade5134665cadd78c5c9" },
    gh("junegunn/vim-easy-align", "9815a55dbcd817784458df7a18acacc6f82b1241"),
    gh("junegunn/fzf", "f344eab223f217f3ab2bad8005c4eedb19a96634"),
    gh("junegunn/fzf.vim", "fe5f1fd45418c1a4d905f44a59357008058cc789"),
    gh("nanotee/zoxide.vim", "d4c3d088a70a4edae9def6209644c092f4221fe5"),
    gh("nvim-lua/plenary.nvim", "74b06c6c75e4eeb3108ec01852001636d85a932b"),
    gh("kdheepak/lazygit.nvim", "8557434b285217fd0e284da252638567cebb3240"),
    gh("mikavilpas/yazi.nvim", "7ef79c6d36cd0c83605f9eefcfc0ac8f0d3fdbc2"),
    gh("prettier/vim-prettier", "c4d3e8588d83df638dcca8087cf9741433d3ca43"),
  }, { confirm = false })
end

pcall(vim.cmd.colorscheme, "catppuccin-mocha")

local ok, yazi = pcall(require, "yazi")
if ok then yazi.setup({}) end
vim.keymap.set("n", "<leader>gg", "<cmd>LazyGit<cr>", { desc = "LazyGit" })
vim.keymap.set("n", "<leader>-", "<cmd>Yazi<cr>", { desc = "Yazi (current file)" })
