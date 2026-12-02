local api = vim.api
local config = require("commit-history.config")
local conflict = require("commit-history.conflict")
local unified = require("commit-history.unified")
local util = require("commit-history.util")

local WARN = vim.log.levels.WARN
local marker_ns = api.nvim_create_namespace("commit-history-conflict-markers")
local unified_ns = api.nvim_create_namespace("commit-history-unified")

local UNIFIED_STATUSCOLUMN = "%!v:lua.require'commit-history.unified'.statuscolumn()"
local UNIFIED_WIN_OPTS = {
  number = false,
  relativenumber = false,
  statuscolumn = UNIFIED_STATUSCOLUMN,
  signcolumn = "no",
  foldcolumn = "0",
  foldmethod = "manual",
  foldenable = true,
  foldlevel = 0,
}
local UNIFIED_LINE_HL = { ["-"] = "CommitHistoryUnifiedDelete", ["+"] = "CommitHistoryUnifiedAdd" }
local UNIFIED_TEXT_HL = { ["-"] = "CommitHistoryUnifiedDeleteText", ["+"] = "CommitHistoryUnifiedAddText" }

local MERGE_LAYOUTS = {
  "diff3_horizontal",
  "diff3_mixed",
  "diff4_mixed",
  "diff1_plain",
}

local Diff = {}
Diff.__index = Diff

local M = {}

local function scratch(name, lines)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].swapfile = false
  vim.bo[buf].undolevels = -1
  pcall(api.nvim_buf_set_name, buf, name)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
  return buf
end

local function set_lines(buf, lines)
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
end

local function to_lines(data)
  if data:sub(1, 8000):find("\0", 1, true) then
    return nil
  end
  if data:find("\r\n", 1, true) then
    data = data:gsub("\r\n", "\n")
  end
  local lines = vim.split(data, "\n", { plain = true })
  if lines[#lines] == "" then
    lines[#lines] = nil
  end
  return lines
end

local function is_binary_file(path)
  local f = io.open(path, "rb")
  if not f then
    return false
  end
  local head = f:read(8000) or ""
  f:close()
  return head:find("\0", 1, true) ~= nil
end

function M.new(view)
  local merge_layout = config.options.merge_layout or "diff3_horizontal"
  if not vim.tbl_contains(MERGE_LAYOUTS, merge_layout) then
    merge_layout = "diff3_horizontal"
  end
  local self = setmetatable({
    view = view,
    blobs = {},
    lru = {},
    clock = 0,
    token = 0,
    owned = {},
    mapped = {},
    diag_disabled = {},
    layout = "diff2",
    merge_layout = merge_layout,
    unified = config.options.diff_view == "unified",
    before_win = view.before_win,
    after_win = view.after_win,
    wins = { view.before_win, view.after_win },
    rebuilding = false,
  }, Diff)
  local prefix = string.format("commithistory://%d/", view.id)
  self.empty = {
    scratch(prefix .. "empty-1", {}),
    scratch(prefix .. "empty-2", {}),
    scratch(prefix .. "empty-3", {}),
    scratch(prefix .. "empty-4", {}),
  }
  self.msg = { scratch(prefix .. "message-before", {}), scratch(prefix .. "message-after", {}) }
  self.unified_buf = scratch(prefix .. "unified", {})
  for _, buf in ipairs(vim.list_extend(vim.list_slice(self.empty), self.msg)) do
    self:_mark_owned(buf)
  end
  self:_mark_owned(self.unified_buf)
  for lhs, delta in pairs({ ["]c"] = 1, ["[c"] = -1 }) do
    vim.keymap.set("n", lhs, function()
      self:_jump_unified_hunk(delta)
    end, { buffer = self.unified_buf, nowait = true, silent = true, desc = "CommitHistory: Jump to hunk" })
  end
  return self
end

function Diff:_mark_owned(buf)
  self.owned[buf] = true
  local km = config.options.keymaps
  local view = self.view
  local maps = {
    { km.next_file, function() view:next_file(1) end, "Next file" },
    { km.prev_file, function() view:next_file(-1) end, "Previous file" },
    { km.close, function() view:close() end, "Close" },
    { km.refresh, function() view:reload() end, "Refresh" },
    { km.toggle_unified, function() view:toggle_unified() end, "Toggle unified diff" },
  }
  for _, m in ipairs(maps) do
    if m[1] then
      vim.keymap.set("n", m[1], m[2], { buffer = buf, nowait = true, silent = true, desc = "CommitHistory: " .. m[3] })
    end
  end
end

function Diff:_set_dynamic_maps(bufs, is_merge)
  self:_drop_maps()
  local km = config.options.keymaps
  local view = self.view
  local seen = {}
  for _, buf in ipairs(bufs) do
    if buf and api.nvim_buf_is_valid(buf) and not seen[buf] then
      seen[buf] = true
      local specs = {}
      if not self.owned[buf] then
        specs[#specs + 1] = { "n", km.next_file, function() view:next_file(1) end, "Next file" }
        specs[#specs + 1] = { "n", km.prev_file, function() view:next_file(-1) end, "Previous file" }
      end
      specs[#specs + 1] = { "n", km.toggle_resolve, function() view:toggle_resolve() end, "Mark or unmark conflict resolved" }
      if is_merge then
        vim.list_extend(specs, {
          { "n", km.cycle_layout, function() view:cycle_layout() end, "Cycle merge layout" },
          { "n", km.next_conflict, function() self:jump_conflict(1) end, "Next conflict" },
          { "n", km.prev_conflict, function() self:jump_conflict(-1) end, "Previous conflict" },
          { "n", km.conflict_ours, function() self:choose_conflict("ours") end, "Choose OURS for conflict" },
          { "n", km.conflict_theirs, function() self:choose_conflict("theirs") end, "Choose THEIRS for conflict" },
          { "n", km.conflict_base, function() self:choose_conflict("base") end, "Choose BASE for conflict" },
          { "n", km.conflict_all, function() self:choose_conflict("all") end, "Choose all sides for conflict" },
          { "n", km.conflict_none, function() self:choose_conflict("none") end, "Delete conflict region" },
          { "n", km.conflict_ours_all, function() self:choose_all_conflicts("ours") end, "Choose OURS for whole file" },
          { "n", km.conflict_theirs_all, function() self:choose_all_conflicts("theirs") end, "Choose THEIRS for whole file" },
          { "n", km.conflict_base_all, function() self:choose_all_conflicts("base") end, "Choose BASE for whole file" },
          { "n", km.conflict_all_all, function() self:choose_all_conflicts("all") end, "Choose all sides for whole file" },
          { "n", km.conflict_none_all, function() self:choose_all_conflicts("none") end, "Delete all conflicts in file" },
          { { "n", "x" }, km.diffget_base, function() self:diffget("base") end, "Obtain hunk from BASE" },
          { { "n", "x" }, km.diffget_ours, function() self:diffget("ours") end, "Obtain hunk from OURS" },
          { { "n", "x" }, km.diffget_theirs, function() self:diffget("theirs") end, "Obtain hunk from THEIRS" },
        })
      end
      local installed = {}
      for _, s in ipairs(specs) do
        local modes, lhs, fn, desc = s[1], s[2], s[3], s[4]
        if lhs then
          local mode_list = type(modes) == "table" and modes or { modes }
          vim.keymap.set(mode_list, lhs, fn, { buffer = buf, nowait = true, silent = true, desc = "CommitHistory: " .. desc })
          for _, mode in ipairs(mode_list) do
            installed[#installed + 1] = { mode, lhs }
          end
        end
      end
      if #installed > 0 then
        self.mapped[buf] = installed
      end
    end
  end
end

function Diff:_drop_maps()
  for buf, list in pairs(self.mapped) do
    if api.nvim_buf_is_valid(buf) then
      for _, item in ipairs(list) do
        pcall(vim.keymap.del, item[1], item[2], { buffer = buf })
      end
    end
    self.mapped[buf] = nil
  end
end

function Diff:_clear_merge_state()
  local ms = self.merge_state
  if not ms then
    return
  end
  self.merge_state = nil
  if ms.autocmd then
    pcall(api.nvim_del_autocmd, ms.autocmd)
  end
  local buf = ms.local_buf
  if buf and api.nvim_buf_is_valid(buf) then
    pcall(api.nvim_buf_clear_namespace, buf, marker_ns, 0, -1)
    if self.diag_disabled[buf] then
      self.diag_disabled[buf] = nil
      if vim.diagnostic and vim.diagnostic.enable then
        pcall(vim.diagnostic.enable, true, { bufnr = buf })
      end
    end
  end
end

function Diff:valid()
  if #self.wins == 0 then
    return false
  end
  for _, win in ipairs(self.wins) do
    if not api.nvim_win_is_valid(win) then
      return false
    end
  end
  return true
end

function Diff:is_pane(win)
  for _, w in ipairs(self.wins) do
    if w == win then
      return true
    end
  end
  return false
end

function Diff:_ensure_layout(kind)
  if self.layout == kind and self:valid() then
    return true
  end
  local view = self.view
  local pivot
  for _, w in ipairs(self.wins) do
    if api.nvim_win_is_valid(w) then
      pivot = w
      break
    end
  end
  if not pivot then
    return false
  end
  local cur_win = api.nvim_get_current_win()
  local in_panel = cur_win == view.panel_win
  self.rebuilding = true
  for _, w in ipairs(self.wins) do
    if api.nvim_win_is_valid(w) then
      api.nvim_win_call(w, function()
        vim.cmd("diffoff")
      end)
    end
  end
  api.nvim_win_set_buf(pivot, self.empty[1])
  if self.unified_opts then
    for name, value in pairs(self.unified_opts) do
      vim.wo[pivot][name] = value
    end
    self.unified_opts = nil
  end
  for _, w in ipairs(self.wins) do
    if w ~= pivot and api.nvim_win_is_valid(w) then
      pcall(api.nvim_win_close, w, true)
    end
  end
  self.before_win, self.after_win = nil, nil
  self.ours_win, self.local_win, self.theirs_win, self.base_win = nil, nil, nil, nil
  self.unified_win = nil

  if kind == "diff2" then
    api.nvim_win_call(pivot, function()
      vim.cmd("aboveleft vsplit")
      self.before_win = api.nvim_get_current_win()
    end)
    self.after_win = pivot
    self.wins = { self.before_win, self.after_win }
  elseif kind == "diff1_plain" then
    self.local_win = pivot
    self.wins = { self.local_win }
  elseif kind == "diff3_horizontal" then
    api.nvim_win_call(pivot, function()
      vim.cmd("aboveleft vsplit")
      self.ours_win = api.nvim_get_current_win()
    end)
    api.nvim_win_call(pivot, function()
      vim.cmd("aboveleft vsplit")
      self.local_win = api.nvim_get_current_win()
    end)
    self.theirs_win = pivot
    self.wins = { self.ours_win, self.local_win, self.theirs_win }
  elseif kind == "diff3_mixed" then
    api.nvim_win_call(pivot, function()
      vim.cmd("belowright split")
      self.local_win = api.nvim_get_current_win()
    end)
    api.nvim_win_call(pivot, function()
      vim.cmd("aboveleft vsplit")
      self.ours_win = api.nvim_get_current_win()
    end)
    self.theirs_win = pivot
    self.wins = { self.ours_win, self.local_win, self.theirs_win }
  elseif kind == "diff4_mixed" then
    api.nvim_win_call(pivot, function()
      vim.cmd("belowright split")
      self.local_win = api.nvim_get_current_win()
    end)
    api.nvim_win_call(pivot, function()
      vim.cmd("aboveleft vsplit")
      self.ours_win = api.nvim_get_current_win()
    end)
    api.nvim_win_call(pivot, function()
      vim.cmd("aboveleft vsplit")
      self.base_win = api.nvim_get_current_win()
    end)
    self.theirs_win = pivot
    self.wins = { self.ours_win, self.base_win, self.theirs_win, self.local_win }
  elseif kind == "unified" then
    self.unified_win = pivot
    self.wins = { pivot }
    self.unified_opts = {}
    for name in pairs(UNIFIED_WIN_OPTS) do
      self.unified_opts[name] = vim.wo[pivot][name]
    end
  end

  view.before_win = self.before_win or self.ours_win or self.local_win or self.unified_win
  view.after_win = self.after_win or self.local_win or self.unified_win
  if api.nvim_win_is_valid(view.panel_win) then
    api.nvim_win_set_width(view.panel_win, view.panel_width or config.options.panel_width)
  end
  vim.cmd("wincmd =")
  local target_focus = in_panel and view.panel_win or view.after_win
  if target_focus and api.nvim_win_is_valid(target_focus) then
    api.nvim_set_current_win(target_focus)
  end
  self.layout = kind
  self.rebuilding = false
  return true
end

function Diff:_evict()
  local keys = vim.tbl_keys(self.blobs)
  local excess = #keys - config.options.max_buffers
  if excess <= 0 then
    return
  end
  table.sort(keys, function(a, b)
    return (self.lru[a] or 0) < (self.lru[b] or 0)
  end)
  local shown = {}
  for _, win in ipairs(self.wins) do
    if api.nvim_win_is_valid(win) then
      shown[api.nvim_win_get_buf(win)] = true
    end
  end
  for _, key in ipairs(keys) do
    if excess <= 0 then
      break
    end
    local buf = self.blobs[key]
    if not shown[buf] then
      self.blobs[key], self.lru[key] = nil, nil
      self.owned[buf] = nil
      if api.nvim_buf_is_valid(buf) then
        pcall(api.nvim_buf_delete, buf, { force = true })
      end
      excess = excess - 1
    end
  end
end

function Diff:_lines_buf(key, name, path, lines, byte_len)
  self.clock = self.clock + 1
  local buf = self.blobs[key]
  if buf and api.nvim_buf_is_valid(buf) then
    self.lru[key] = self.clock
    return buf
  end
  buf = scratch(name, lines)
  if (byte_len or 0) <= config.options.max_highlight_bytes then
    local ft = vim.filetype.match({ filename = path, buf = buf })
    if ft then
      vim.bo[buf].filetype = ft
    end
  end
  self:_mark_owned(buf)
  self.blobs[key] = buf
  self.lru[key] = self.clock
  self:_evict()
  return buf
end

function Diff:_blob_buf(rev, path, data)
  local key = rev .. "\0" .. path
  local existing = self.blobs[key]
  if existing and api.nvim_buf_is_valid(existing) then
    self.clock = self.clock + 1
    self.lru[key] = self.clock
    return existing
  end
  local lines = to_lines(data)
  if not lines then
    return nil, "binary"
  end
  local name = string.format("commithistory://%d/%s/%s", self.view.id, rev:sub(1, 12), path)
  return self:_lines_buf(key, name, path, lines, #data)
end

function Diff:_wdir_buf(path)
  local abs = self.view.root .. "/" .. path
  local stat = vim.uv.fs_stat(abs)
  if not stat or stat.type ~= "file" then
    return nil, "missing"
  end
  if is_binary_file(abs) then
    return nil, "binary"
  end
  local buf = vim.fn.bufadd(abs)
  vim.bo[buf].buflisted = true
  vim.fn.bufload(buf)
  return buf
end

function Diff:sync()
  local win = self.local_win or self.after_win
  if not (win and api.nvim_win_is_valid(win)) then
    return
  end
  local buf = api.nvim_win_get_buf(win)
  local name = api.nvim_buf_get_name(buf)
  if vim.bo[buf].buftype == "" and name ~= "" and vim.uv.fs_stat(name) then
    vim.cmd.checktime(buf)
  end
  if self.merge_state and self.merge_state.local_buf == buf then
    self:_refresh_conflict_markers()
  end
end

function Diff:_side_buf(side, index)
  if side.kind == "absent" then
    return self.empty[index]
  elseif side.kind == "wdir" then
    local buf, note = self:_wdir_buf(side.path)
    if note == "missing" then
      return self.empty[index]
    end
    return buf, note
  end
  local data = self.view.store:read(side.rev, side.path)
  if not data then
    return self.empty[index]
  end
  return self:_blob_buf(side.rev, side.path, data)
end

local function bar(tag, hl, text)
  return string.format("%%#%s# %s %%* %s", hl, tag, util.escape_statusline(text or ""))
end

function Diff:_winbars(labels)
  if self.layout == "unified" then
    if self.unified_win and api.nvim_win_is_valid(self.unified_win) then
      vim.wo[self.unified_win].winbar = bar("−", "CommitHistoryWinbarBefore", labels.before)
        .. "  "
        .. bar("+", "CommitHistoryWinbarAfter", labels.after)
    end
    return
  end
  if self.layout == "diff2" then
    if self.before_win and api.nvim_win_is_valid(self.before_win) then
      vim.wo[self.before_win].winbar = bar("BEFORE", "CommitHistoryWinbarBefore", labels.before)
    end
    if self.after_win and api.nvim_win_is_valid(self.after_win) then
      vim.wo[self.after_win].winbar = bar("AFTER", "CommitHistoryWinbarAfter", labels.after)
    end
    return
  end
  if self.ours_win and api.nvim_win_is_valid(self.ours_win) then
    vim.wo[self.ours_win].winbar = bar("OURS", "CommitHistoryWinbarOurs", labels.ours)
  end
  if self.local_win and api.nvim_win_is_valid(self.local_win) then
    vim.wo[self.local_win].winbar = bar("LOCAL", "CommitHistoryWinbarLocal", labels.local_label or labels.after)
  end
  if self.theirs_win and api.nvim_win_is_valid(self.theirs_win) then
    vim.wo[self.theirs_win].winbar = bar("THEIRS", "CommitHistoryWinbarTheirs", labels.theirs)
  end
  if self.base_win and api.nvim_win_is_valid(self.base_win) then
    vim.wo[self.base_win].winbar = bar("BASE", "CommitHistoryWinbarBase", labels.base)
  end
end

function Diff:_display(before_buf, after_buf, labels, diff, key)
  self:_clear_merge_state()
  self.last_display = { before_buf, after_buf, labels, diff, key }
  if self.unified then
    return self:_display_unified(before_buf, after_buf, labels, diff, key)
  end
  if not self:_ensure_layout("diff2") then
    return
  end
  local bw, aw = self.before_win, self.after_win
  for _, win in ipairs({ bw, aw }) do
    api.nvim_win_call(win, function()
      vim.cmd("diffoff")
    end)
  end
  api.nvim_win_set_buf(bw, before_buf)
  api.nvim_win_set_buf(aw, after_buf)
  self:_set_dynamic_maps(diff and { after_buf } or {}, false)
  if diff then
    for _, win in ipairs({ bw, aw }) do
      api.nvim_win_call(win, function()
        vim.cmd("diffthis")
      end)
    end
  end
  self:_winbars(labels)
  self.labels = labels
  for _, win in ipairs({ bw, aw }) do
    api.nvim_win_set_cursor(win, { 1, 0 })
  end
  local restore = self.restore_line
  if diff and restore then
    local win = restore.old and bw or aw
    local line = restore.old or restore.new
    local count = api.nvim_buf_line_count(api.nvim_win_get_buf(win))
    api.nvim_win_set_cursor(win, { math.max(1, math.min(line, count)), 0 })
    if api.nvim_get_current_win() ~= self.view.panel_win then
      api.nvim_set_current_win(win)
    end
  elseif diff then
    api.nvim_win_call(aw, function()
      if vim.fn.diff_hlID(1, 1) == 0 then
        pcall(vim.cmd, "normal! ]c")
      end
    end)
  end
end

function Diff:_apply_unified_opts(win)
  for name, value in pairs(UNIFIED_WIN_OPTS) do
    vim.wo[win][name] = value
  end
end

function Diff:_display_unified(before_buf, after_buf, labels, diff, key)
  if not self:_ensure_layout("unified") then
    return
  end
  local win = self.unified_win
  api.nvim_win_call(win, function()
    vim.cmd("diffoff")
  end)
  self:_set_dynamic_maps({}, false)
  if not diff then
    self.unified_key = nil
    local has_before = api.nvim_buf_get_lines(before_buf, 0, -1, false)[1] ~= nil
    api.nvim_win_set_buf(win, has_before and before_buf or after_buf)
    self:_apply_unified_opts(win)
    self:_winbars(labels)
    self.labels = labels
    return
  end
  local buf = self.unified_buf
  local same = key ~= nil and self.unified_key == key and api.nvim_win_get_buf(win) == buf
  local saved_view = same and api.nvim_win_call(win, vim.fn.winsaveview) or nil
  for _, src in ipairs({ before_buf, after_buf }) do
    if vim.bo[src].buftype == "" and api.nvim_buf_get_name(src) ~= "" then
      pcall(vim.cmd.checktime, src)
    end
  end
  local u = unified.build(
    api.nvim_buf_get_lines(before_buf, 0, -1, false),
    api.nvim_buf_get_lines(after_buf, 0, -1, false),
    unified.context()
  )
  set_lines(buf, u.lines)
  local ft = vim.bo[after_buf].filetype
  if ft == "" then
    ft = vim.bo[before_buf].filetype
  end
  if vim.bo[buf].filetype ~= ft then
    vim.bo[buf].filetype = ft
  end
  api.nvim_buf_clear_namespace(buf, unified_ns, 0, -1)
  for row, kind in ipairs(u.kind) do
    local line_hl = UNIFIED_LINE_HL[kind]
    if line_hl then
      api.nvim_buf_set_extmark(buf, unified_ns, row - 1, 0, { line_hl_group = line_hl, priority = 10 })
      local span = u.inline[row]
      if span and span[2] > span[1] then
        api.nvim_buf_set_extmark(buf, unified_ns, row - 1, span[1], {
          end_col = span[2],
          hl_group = UNIFIED_TEXT_HL[kind],
          priority = 20,
        })
      end
    end
  end
  unified.attach(buf, u)
  self.unified_key = key
  api.nvim_win_set_buf(win, buf)
  self:_apply_unified_opts(win)
  api.nvim_win_call(win, function()
    vim.cmd("normal! zE")
    for _, f in ipairs(u.folds) do
      vim.cmd(string.format("%d,%dfold", f[1], f[2]))
    end
  end)
  self:_winbars(labels)
  self.labels = labels
  local restore = self.restore_line
  local target
  if restore then
    local field = restore.old and u.old or u.new
    local want = restore.old or restore.new
    local best
    for row = 1, #u.lines do
      local n = field[row]
      if n and n <= want then
        best = row
      end
      if n and n >= want then
        break
      end
    end
    target = best or 1
  elseif saved_view then
    api.nvim_win_call(win, function()
      vim.fn.winrestview(saved_view)
    end)
    return
  else
    target = u.hunks[1] or 1
  end
  api.nvim_win_set_cursor(win, { math.max(1, math.min(target, #u.lines)), 0 })
  api.nvim_win_call(win, function()
    vim.cmd("normal! zv")
  end)
end

function Diff:_jump_unified_hunk(delta)
  local win = api.nvim_get_current_win()
  local meta = unified.meta(api.nvim_win_get_buf(win))
  if not (meta and meta.hunks[1]) then
    return
  end
  local row = api.nvim_win_get_cursor(win)[1]
  local target
  for _, h in ipairs(meta.hunks) do
    if delta > 0 and h > row then
      target = h
      break
    elseif delta < 0 and h < row then
      target = h
    end
  end
  if target then
    api.nvim_win_set_cursor(win, { target, 0 })
    vim.cmd("normal! zv")
  end
end

function Diff:_cursor_line()
  if self.layout == "unified" then
    local win = self.unified_win
    if not (win and api.nvim_win_is_valid(win)) then
      return nil
    end
    local meta = unified.meta(api.nvim_win_get_buf(win))
    if not meta then
      return nil
    end
    local row = api.nvim_win_get_cursor(win)[1]
    if meta.new[row] then
      return { new = meta.new[row] }
    elseif meta.old[row] then
      return { old = meta.old[row] }
    end
    return nil
  elseif self.layout == "diff2" then
    local bw, aw = self.before_win, self.after_win
    if api.nvim_get_current_win() == bw and api.nvim_win_is_valid(bw) then
      return { old = api.nvim_win_get_cursor(bw)[1] }
    elseif aw and api.nvim_win_is_valid(aw) then
      return { new = api.nvim_win_get_cursor(aw)[1] }
    end
  end
  return nil
end

function Diff:toggle_unified()
  self.unified = not self.unified
  if self.merge_state then
    util.notify(self.unified and "Unified diff on; merge conflicts keep their merge layout" or "Side-by-side diff on")
    return
  end
  self.restore_line = self:_cursor_line()
  local ls = self.last_show
  if self.shown_key and ls and ls.key == self.shown_key then
    self.shown_key = nil
    self:show(ls.sides, self.labels or ls.labels, ls.key)
  elseif self.last_display then
    local d = self.last_display
    self:_display(d[1], d[2], self.labels or d[3], d[4], d[5])
  end
  self.restore_line = nil
end

function Diff:_refresh_conflict_markers()
  local ms = self.merge_state
  if not (ms and api.nvim_buf_is_valid(ms.local_buf)) then
    return 0
  end
  local buf = ms.local_buf
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  local conflicts = conflict.parse(lines)
  api.nvim_buf_clear_namespace(buf, marker_ns, 0, -1)
  for _, c in ipairs(conflicts) do
    for _, lnum in ipairs(c.markers or {}) do
      if lnum >= 1 and lnum <= #lines then
        api.nvim_buf_set_extmark(buf, marker_ns, lnum - 1, 0, {
          line_hl_group = "CommitHistoryConflictMarker",
          priority = 200,
        })
      end
    end
  end
  self.view:set_conflict_count(ms.path, #conflicts)
  return #conflicts, conflicts
end

function Diff:_attach_merge_buf(local_buf, path)
  if not self.owned[local_buf] and vim.diagnostic and vim.diagnostic.enable then
    local enabled = true
    if vim.diagnostic.is_enabled then
      local ok, res = pcall(vim.diagnostic.is_enabled, { bufnr = local_buf })
      if ok then
        enabled = res
      end
    end
    if enabled then
      self.diag_disabled[local_buf] = true
      pcall(vim.diagnostic.enable, false, { bufnr = local_buf })
    end
  end
  local autocmd = api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "BufEnter" }, {
    buffer = local_buf,
    callback = function()
      if self.merge_state and self.merge_state.local_buf == local_buf then
        self:_refresh_conflict_markers()
      end
    end,
  })
  self.merge_state.autocmd = autocmd
  self.merge_state.path = path
  return self:_refresh_conflict_markers()
end

function Diff:_display_merge(state, labels, preserve_cursor)
  local saved_cursor
  if preserve_cursor and self.local_win and api.nvim_win_is_valid(self.local_win) then
    if api.nvim_win_get_buf(self.local_win) == state.local_buf then
      saved_cursor = api.nvim_win_get_cursor(self.local_win)
    end
  end
  self:_clear_merge_state()
  local layout = self.merge_layout
  if not self:_ensure_layout(layout) then
    return
  end
  for _, w in ipairs(self.wins) do
    api.nvim_win_call(w, function()
      vim.cmd("diffoff")
    end)
  end
  if self.ours_win then
    api.nvim_win_set_buf(self.ours_win, state.ours_buf)
  end
  if self.base_win then
    api.nvim_win_set_buf(self.base_win, state.base_buf)
  end
  if self.theirs_win then
    api.nvim_win_set_buf(self.theirs_win, state.theirs_buf)
  end
  api.nvim_win_set_buf(self.local_win, state.local_buf)

  local shown_bufs = { state.local_buf }
  if self.ours_win then
    shown_bufs[#shown_bufs + 1] = state.ours_buf
  end
  if self.theirs_win then
    shown_bufs[#shown_bufs + 1] = state.theirs_buf
  end
  if self.base_win then
    shown_bufs[#shown_bufs + 1] = state.base_buf
  end
  self:_set_dynamic_maps(shown_bufs, true)

  if layout ~= "diff1_plain" then
    for _, w in ipairs(self.wins) do
      api.nvim_win_call(w, function()
        vim.cmd("diffthis")
      end)
    end
  end

  self.merge_state = state
  local _, conflicts = self:_attach_merge_buf(state.local_buf, state.path)
  self:_winbars(labels)
  self.labels = labels

  local lcount = api.nvim_buf_line_count(state.local_buf)
  if saved_cursor then
    api.nvim_win_set_cursor(self.local_win, { math.min(saved_cursor[1], math.max(lcount, 1)), saved_cursor[2] })
  else
    for _, w in ipairs(self.wins) do
      api.nvim_win_set_cursor(w, { 1, 0 })
    end
    if conflicts and conflicts[1] then
      local target_line = math.min(conflicts[1].first, math.max(lcount, 1))
      api.nvim_win_call(self.local_win, function()
        api.nvim_win_set_cursor(self.local_win, { target_line, 0 })
        pcall(vim.cmd, "normal! zz")
      end)
    end
  end
end

function Diff:_message(before_text, after_text, labels)
  self.shown_key = nil
  set_lines(self.msg[1], before_text and before_text ~= "" and { "", "  " .. before_text } or {})
  set_lines(self.msg[2], after_text and after_text ~= "" and { "", "  " .. after_text } or {})
  self:_display(self.msg[1], self.msg[2], labels or { before = "", after = "" }, false)
end

function Diff:message(before_text, after_text, labels)
  self.token = self.token + 1
  self:_message(before_text, after_text, labels)
end

function Diff:update_labels(labels)
  self:_winbars(labels)
  self.labels = labels
end

---@param sides table from Model:sides
---@param key string identity of the content being shown; repeated calls with the same key are no-ops
function Diff:show(sides, labels, key)
  local two_way = self.unified and "unified" or "diff2"
  if key and key == self.shown_key and self.layout == two_way then
    local live = sides.before.kind == "wdir" or sides.after.kind == "wdir"
    if not (self.unified and live) then
      return self:update_labels(labels)
    end
  end
  self.last_show = { sides = sides, labels = labels, key = key }
  self.token = self.token + 1
  local token = self.token
  local store = self.view.store
  local needs = {}
  for _, side in ipairs({ sides.before, sides.after }) do
    if side.kind == "blob" and not store:known(side.rev, side.path) then
      needs[#needs + 1] = side
    end
  end
  local function render()
    if token ~= self.token or not self.view:valid() then
      return
    end
    local before_buf, before_note = self:_side_buf(sides.before, 1)
    local after_buf, after_note = self:_side_buf(sides.after, 2)
    if before_note == "binary" or after_note == "binary" then
      self:_message("Binary file", "Binary file", labels)
      self.shown_key = key
      return
    end
    self:_display(before_buf, after_buf, labels, true, key)
    self.shown_key = key
  end
  if #needs == 0 then
    return render()
  end
  self:_message("Loading…", "Loading…", labels)
  local pending, first_err = #needs, nil
  for _, side in ipairs(needs) do
    store:ensure(side.rev, { side.path }, 100, function(err)
      first_err = first_err or err
      pending = pending - 1
      if pending == 0 then
        if first_err then
          if token == self.token then
            self:_message("Couldn't load: " .. first_err, "", labels)
          end
          return
        end
        render()
      end
    end)
  end
end

function Diff:show_merge(msides, labels_fn, key, on_ready)
  if key and key == self.shown_key and self.merge_state and self.layout == self.merge_layout then
    local resolved_labels = type(labels_fn) == "function" and labels_fn(self.merge_state.split_meta) or labels_fn
    self:_refresh_conflict_markers()
    self:update_labels(resolved_labels)
    if on_ready then
      on_ready()
    end
    return
  end
  self.token = self.token + 1
  local token = self.token
  local store = self.view.store
  local needs = {}
  local candidate_sides = msides.mode == "snapshot" and { msides.local_side, msides.snapshot }
    or { msides.ours, msides.local_side, msides.theirs, msides.base }
  for _, side in ipairs(candidate_sides) do
    if side and side.kind == "blob" and not store:known(side.rev, side.path) then
      needs[#needs + 1] = side
    end
  end

  local function render()
    if token ~= self.token or not self.view:valid() then
      return
    end
    local local_buf, local_note = self:_side_buf(msides.local_side, 2)
    if local_note == "binary" then
      local fallback = type(labels_fn) == "function" and labels_fn(nil) or labels_fn
      self:_message("Binary file", "Binary file", { before = fallback.ours or "", after = fallback.local_label or "" })
      self.shown_key = key
      return
    end
    local ours_buf, theirs_buf, base_buf, base_lines, split_meta
    if msides.mode == "snapshot" then
      local raw = store:read(msides.snapshot.rev, msides.snapshot.path)
      if not raw then
        local fallback = type(labels_fn) == "function" and labels_fn(nil) or labels_fn
        self:_message("Couldn't read conflict snapshot", "", { before = "", after = fallback.local_label or "" })
        return
      end
      local split, snote = conflict.split_snapshot(raw)
      if snote == "binary" or not split then
        local fallback = type(labels_fn) == "function" and labels_fn(nil) or labels_fn
        self:_message("Binary file", "Binary file", { before = "", after = fallback.local_label or "" })
        self.shown_key = key
        return
      end
      local rev_short = msides.snapshot.rev:sub(1, 12)
      local p = msides.after_path
      local prefix = string.format("commithistory://%d/%s", self.view.id, rev_short)
      ours_buf = self:_lines_buf(msides.snapshot.rev .. "\0ours\0" .. p, prefix .. "/ours/" .. p, p, split.ours, #raw)
      base_buf = self:_lines_buf(msides.snapshot.rev .. "\0base\0" .. p, prefix .. "/base/" .. p, p, split.base, #raw)
      theirs_buf = self:_lines_buf(msides.snapshot.rev .. "\0theirs\0" .. p, prefix .. "/theirs/" .. p, p, split.theirs, #raw)
      base_lines = split.base
      split_meta = {
        ours_label = split.ours_label,
        base_label = split.base_label,
        theirs_label = split.theirs_label,
      }
    else
      local o_note, t_note, b_note
      ours_buf, o_note = self:_side_buf(msides.ours, 1)
      theirs_buf, t_note = self:_side_buf(msides.theirs, 3)
      base_buf, b_note = self:_side_buf(msides.base, 4)
      if o_note == "binary" or t_note == "binary" or b_note == "binary" then
        local fallback = type(labels_fn) == "function" and labels_fn(nil) or labels_fn
        self:_message("Binary file", "Binary file", { before = fallback.ours or "", after = fallback.local_label or "" })
        self.shown_key = key
        return
      end
      if msides.base.kind == "absent" then
        base_lines = {}
      else
        base_lines = api.nvim_buf_get_lines(base_buf, 0, -1, false)
      end
    end

    local resolved_labels = type(labels_fn) == "function" and labels_fn(split_meta) or labels_fn
    local preserve = self.merge_state ~= nil and self.merge_state.local_buf == local_buf
    self:_display_merge({
      path = msides.after_path,
      ours_buf = ours_buf,
      local_buf = local_buf,
      theirs_buf = theirs_buf,
      base_buf = base_buf,
      base_lines = base_lines,
      split_meta = split_meta,
    }, resolved_labels, preserve)
    self.shown_key = key
    if on_ready then
      on_ready()
    end
  end

  if #needs == 0 then
    return render()
  end
  local loading_labels = type(labels_fn) == "function" and labels_fn(nil) or labels_fn
  self:_message("Loading…", "Loading…", { before = loading_labels.ours or "", after = loading_labels.local_label or "" })
  local pending, first_err = #needs, nil
  for _, side in ipairs(needs) do
    store:ensure(side.rev, { side.path }, 100, function(err)
      first_err = first_err or err
      pending = pending - 1
      if pending == 0 then
        if first_err then
          if token == self.token then
            self:_message("Couldn't load: " .. first_err, "", { before = "", after = loading_labels.local_label or "" })
          end
          return
        end
        render()
      end
    end)
  end
end

function Diff:cycle_layout()
  if not self.merge_state then
    return
  end
  local idx = 1
  for i, name in ipairs(MERGE_LAYOUTS) do
    if name == self.merge_layout then
      idx = i
      break
    end
  end
  self.merge_layout = MERGE_LAYOUTS[idx % #MERGE_LAYOUTS + 1]
  local state = {
    path = self.merge_state.path,
    ours_buf = self.merge_state.ours_buf,
    local_buf = self.merge_state.local_buf,
    theirs_buf = self.merge_state.theirs_buf,
    base_buf = self.merge_state.base_buf,
    base_lines = self.merge_state.base_lines,
    split_meta = self.merge_state.split_meta,
  }
  self:_display_merge(state, self.labels, true)
end

function Diff:jump_conflict(delta)
  local ms = self.merge_state
  local win = self.local_win
  if not (ms and win and api.nvim_win_is_valid(win) and api.nvim_buf_is_valid(ms.local_buf)) then
    return nil
  end
  local lines = api.nvim_buf_get_lines(ms.local_buf, 0, -1, false)
  local conflicts = conflict.parse(lines)
  if #conflicts == 0 then
    util.notify("No conflict markers in this file")
    return nil
  end
  local cursor = api.nvim_win_get_cursor(win)[1]
  local next_idx = conflict.next_index(conflicts, cursor, delta)
  local target = conflicts[next_idx]
  api.nvim_win_call(win, function()
    api.nvim_win_set_cursor(win, { target.first, 0 })
    pcall(vim.cmd, "normal! zz")
  end)
  api.nvim_echo({ { string.format("Conflict [%d/%d]", next_idx, #conflicts), "CommitHistoryConflictCount" } }, false, {})
  return { current = next_idx, total = #conflicts }
end

function Diff:_check_editable()
  local ms = self.merge_state
  if not (ms and api.nvim_buf_is_valid(ms.local_buf)) then
    return nil
  end
  if not vim.bo[ms.local_buf].modifiable then
    util.notify("Read-only commit; check it out (jj edit or jj new) to resolve conflicts", WARN)
    return nil
  end
  return ms
end

function Diff:choose_conflict(target)
  local ms = self:_check_editable()
  local win = self.local_win
  if not (ms and win and api.nvim_win_is_valid(win)) then
    return false
  end
  local lines = api.nvim_buf_get_lines(ms.local_buf, 0, -1, false)
  local cursor = api.nvim_win_get_cursor(win)[1]
  local conflicts, cur = conflict.parse(lines, cursor)
  if not cur then
    util.notify("Move the cursor onto a conflict marker first (]x / [x)", WARN)
    return false
  end
  local replacement = conflict.choose_lines(cur, target, ms.base_lines, conflicts, lines)
  if not replacement then
    util.notify("No base version available for this conflict", WARN)
    return false
  end
  api.nvim_buf_set_lines(ms.local_buf, cur.first - 1, cur.last, false, replacement)
  local lcount = api.nvim_buf_line_count(ms.local_buf)
  local dest_line = math.max(1, math.min(lcount, cur.first + math.max(#replacement - 1, 0)))
  api.nvim_win_set_cursor(win, { dest_line, 0 })
  self:_refresh_conflict_markers()
  pcall(vim.cmd, "diffupdate")
  return true
end

function Diff:choose_all_conflicts(target)
  local ms = self:_check_editable()
  local win = self.local_win
  if not (ms and win and api.nvim_win_is_valid(win)) then
    return false
  end
  local lines = api.nvim_buf_get_lines(ms.local_buf, 0, -1, false)
  local conflicts = conflict.parse(lines)
  if #conflicts == 0 then
    util.notify("No conflict markers in this file")
    return false
  end
  local replacements = {}
  for i, c in ipairs(conflicts) do
    local rep = conflict.choose_lines(c, target, ms.base_lines, conflicts, lines)
    if not rep then
      util.notify("No base version available for this conflict", WARN)
      return false
    end
    replacements[i] = rep
  end
  api.nvim_buf_call(ms.local_buf, function()
    for i = #conflicts, 1, -1 do
      if i < #conflicts then
        pcall(vim.cmd, "undojoin")
      end
      local c = conflicts[i]
      api.nvim_buf_set_lines(ms.local_buf, c.first - 1, c.last, false, replacements[i])
    end
  end)
  local lcount = api.nvim_buf_line_count(ms.local_buf)
  local first_c = conflicts[1]
  local dest_line = math.max(1, math.min(lcount, first_c.first + math.max(#replacements[1] - 1, 0)))
  api.nvim_win_set_cursor(win, { dest_line, 0 })
  self:_refresh_conflict_markers()
  pcall(vim.cmd, "diffupdate")
  return true
end

function Diff:diffget(target)
  local ms = self:_check_editable()
  local win = self.local_win
  if not (ms and win and api.nvim_win_is_valid(win)) then
    return
  end
  if self.layout == "diff1_plain" then
    util.notify("Switch to a 3-way or 4-way layout (g<C-x>) to obtain diff hunks", WARN)
    return
  end
  local src_buf
  if target == "ours" then
    src_buf = ms.ours_buf
  elseif target == "theirs" then
    src_buf = ms.theirs_buf
  elseif target == "base" then
    if self.layout ~= "diff4_mixed" then
      util.notify("Switch to 4-way layout (g<C-x>) for 1do, or use <leader>cb", WARN)
      return
    end
    src_buf = ms.base_buf
  end
  if not (src_buf and api.nvim_buf_is_valid(src_buf)) then
    return
  end
  local mode = api.nvim_get_mode().mode
  local range = ""
  if mode:match("^[vV\22]") and api.nvim_get_current_win() == win then
    local l1, l2 = vim.fn.line("."), vim.fn.line("v")
    if l1 > l2 then
      l1, l2 = l2, l1
    end
    range = string.format("%d,%d", l1, l2)
    api.nvim_feedkeys(api.nvim_replace_termcodes("<Esc>", true, false, true), "nx", false)
  else
    local lines = api.nvim_buf_get_lines(ms.local_buf, 0, -1, false)
    local cursor = api.nvim_win_get_cursor(win)[1]
    local _, cur = conflict.parse(lines, cursor)
    if cur then
      range = string.format("%d,%d", cur.first, cur.last)
    end
  end
  api.nvim_win_call(win, function()
    pcall(vim.cmd, string.format("%sdiffget %d", range, src_buf))
  end)
  self:_refresh_conflict_markers()
  pcall(vim.cmd, "diffupdate")
end

function Diff:close()
  self:_clear_merge_state()
  self:_drop_maps()
  for buf in pairs(self.diag_disabled) do
    if api.nvim_buf_is_valid(buf) and vim.diagnostic and vim.diagnostic.enable then
      pcall(vim.diagnostic.enable, true, { bufnr = buf })
    end
    self.diag_disabled[buf] = nil
  end
  local bufs = vim.tbl_values(self.blobs)
  vim.list_extend(bufs, self.empty)
  vim.list_extend(bufs, self.msg)
  unified.detach(self.unified_buf)
  bufs[#bufs + 1] = self.unified_buf
  for _, buf in ipairs(bufs) do
    if api.nvim_buf_is_valid(buf) then
      pcall(api.nvim_buf_delete, buf, { force = true })
    end
  end
  self.blobs = {}
  self.owned = {}
end

return M
