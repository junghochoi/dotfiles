if vim.g.loaded_commit_history then
  return
end
vim.g.loaded_commit_history = true

vim.api.nvim_create_user_command("CommitHistoryView", function()
  require("commit-history").open()
end, { desc = "Browse the commit stack and local changes as diffs, or refresh the open view" })
