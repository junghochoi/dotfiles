local M = {}

M.defaults = {
  stack = "full",
  panel_width = 50,
  max_jobs = 3,
  max_buffers = 60,
  max_highlight_bytes = 2 * 1024 * 1024,
  cache = {
    dir = vim.fn.stdpath("cache") .. "/commit-history",
    max_age_days = 7,
  },
  fig = {
    cmd = nil,
    base_revset = "p4base",
  },
  icons = {
    wdir = "◌",
    current = "@",
    commit = "○",
    base = "◆",
    selected = "▌",
    active_file = "▸",
    lgtm = "✓",
    mailed = "✉",
    comments = "",
  },
  keymaps = {
    select = "<CR>",
    next_file = "<Tab>",
    prev_file = "<S-Tab>",
    refresh = "R",
    close = "q",
    info = "i",
    open_file = "gf",
    help = "g?",
  },
}

M.options = vim.deepcopy(M.defaults)

function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
end

return M
