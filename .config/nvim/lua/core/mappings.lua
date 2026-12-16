vim.g.mapleader = " "

local map = vim.keymap.set
local fzf_lua = require('fzf-lua')
local custom_funcs = require('core.custom_functions')

map({ "n", "v" }, ";", ":", { desc = "CMD enter command mode" })
map({ "n", "v" }, "K", "5k")
map({ "n", "v" }, "J", "5j")
map({ "n", "v" }, "L", "5l")
map({ "n", "v" }, "H", "5h")

map("n", "<leader>rn", vim.lsp.buf.rename, { desc = "Rename Symbol" })
map("n", "<leader>br", custom_funcs.copy_relative_path, { desc = "Copy relative path to clipboard" })


--neo-tree
map("n", "<C-n>", ":Neotree filesystem toggle<CR>")
map("n", "<C-n>", ":Neotree filesystem reveal<CR>")


-- fzf-lua
map("n", "<leader>ff", fzf_lua.files, { desc = "fzf_lua files" })
map("n", "<leader>fg", fzf_lua.live_grep, { desc = "fzf_lua files" })
map("n", "<leader>fb", fzf_lua.buffers, { desc = "fzf_lua buffers" })


-- tmux navigator
map("n", "<C-h>", "<cmd>TmuxNavigateLeft<cr>")
map("n", "<C-l>", "<cmd>TmuxNavigateRight<cr>")
map("n", "<C-k>", "<cmd>TmuxNavigateUp<cr>")
map("n", "<C-j>", "<cmd>TmuxNavigateDown<cr>")

map("n", "<C-Up>", "<cmd>resize +2<cr>", { desc = "Increase Window Height" })
map("n", "<C-Down>", "<cmd>resize -2<cr>", { desc = "Decrease Window Height" })
map("n", "<C-Right>", "<cmd>vertical resize +2<cr>", { desc = "Increase Window Width" })
map("n", "<C-Left>", "<cmd>vertical resize -2<cr>", { desc = "Decrease Window Width" })

-- conform.nvim
map("n", "<leader>fm", function()
  require("conform").format()
end, { desc = "Format current file with conform" })

-- linting
map("n", "<leader>ll", function()
  print("Linting current file")
  require("lint").try_lint()
end, { desc = "Trigger linting for the current file" })

-- Harpoon!
map("n", "<leader>e", function()
  require("harpoon.ui").toggle_quick_menu()
end, { desc = "Open Harpoon Quickselect menu" })
map("n", "<C-a>", function()
  require("harpoon.mark").add_file()
end, { desc = "Open Harpoon Quickselect menu" })

-- Trouble and LSP nvim
map("n", "<leader>tt", "<cmd>Trouble diagnostics toggle focus=true<cr>", { desc = "Trouble Diagnostics" })
map(
  "n",
  "<leader>ts",
  "<cmd>Trouble lsp_document_symbols toggle focus=true win.position=left<cr>",
  { desc = "Trouble Document Symobls" }
)
map("n", "<leader>td", "<cmd>Trouble lsp_definitions toggle focus=true  <cr>", { desc = "Trouble LSP definitions" })
map("n", "<leader>tr", "<cmd>Trouble lsp_references toggle focus=true <cr>", { desc = "Trouble LSP References" })
map("n", "<leader>th", function() vim.lsp.buf.hover({ border = "rounded" }) end, { desc = "lsp hover" })

map('n', '<leader>ca', vim.lsp.buf.code_action, { desc = "LSP code action" })


--
