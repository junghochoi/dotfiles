local M = {}

function M.setup(opts)
  require("commit-history.config").setup(opts)
end

function M.open()
  return require("commit-history.view").open()
end

return M
