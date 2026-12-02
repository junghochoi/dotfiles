local M = {}

M.defaults = {
  stack = "full",
  panel_width = 50,
  merge_layout = "diff3_horizontal",
  diff_view = "split",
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
  jj = {
    cmd = "jj",
  },
  icons = {
    wdir = "◌",
    current = "@",
    commit = "○",
    base = "◆",
    obsolete = "x",
    orphan = "*",
    warning = "⚠",
    selected = "▌",
    active_file = "▸",
    lgtm = "✓",
    mailed = "✉",
    upload = "↑",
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
    cycle_layout = "g<C-x>",
    toggle_unified = "gu",
    toggle_resolve = "-",
    next_conflict = "]x",
    prev_conflict = "[x",
    conflict_ours = "<leader>co",
    conflict_theirs = "<leader>ct",
    conflict_base = "<leader>cb",
    conflict_all = "<leader>ca",
    conflict_none = "dx",
    conflict_ours_all = "<leader>cO",
    conflict_theirs_all = "<leader>cT",
    conflict_base_all = "<leader>cB",
    conflict_all_all = "<leader>cA",
    conflict_none_all = "dX",
    diffget_base = "1do",
    diffget_ours = "2do",
    diffget_theirs = "3do",
  },
}

M.options = vim.deepcopy(M.defaults)

function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
end

return M
