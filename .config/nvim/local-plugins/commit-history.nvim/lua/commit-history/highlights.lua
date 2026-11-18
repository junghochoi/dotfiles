local M = {}

local links = {
  CommitHistoryHeader = "Title",
  CommitHistoryDim = "Comment",
  CommitHistorySection = "Statement",
  CommitHistoryGraph = "Comment",
  CommitHistoryCommit = "Identifier",
  CommitHistoryCurrent = "Special",
  CommitHistoryLocal = "DiagnosticWarn",
  CommitHistoryBase = "Comment",
  CommitHistorySelected = "Function",
  CommitHistoryLgtm = "DiagnosticOk",
  CommitHistoryMailed = "DiagnosticInfo",
  CommitHistoryComments = "DiagnosticWarn",
  CommitHistoryStatusA = "Added",
  CommitHistoryStatusM = "Changed",
  CommitHistoryStatusD = "Removed",
  CommitHistoryStatusR = "Changed",
  CommitHistoryStatusC = "Added",
  CommitHistoryStatusU = "DiagnosticHint",
  CommitHistoryFileDir = "Comment",
  CommitHistoryWinbarBefore = "DiffDelete",
  CommitHistoryWinbarAfter = "DiffAdd",
}

local function apply()
  for name, link in pairs(links) do
    vim.api.nvim_set_hl(0, name, { link = link, default = true })
  end
  vim.api.nvim_set_hl(0, "CommitHistorySelectedTitle", { bold = true, default = true })
end

local registered = false

function M.setup()
  apply()
  if registered then
    return
  end
  registered = true
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("CommitHistoryHighlights", { clear = true }),
    callback = apply,
  })
end

return M
