local api = vim.api
local config = require("commit-history.config")
local util = require("commit-history.util")

local ns = api.nvim_create_namespace("commit-history-panel")

local Line = {}
Line.__index = Line

local function new_line()
  return setmetatable({ parts = {}, hls = {}, len = 0, w = 0 }, Line)
end

function Line:add(text, hl)
  if text == nil or text == "" then
    return self
  end
  if hl and text:find("%S") then
    self.hls[#self.hls + 1] = { self.len, self.len + #text, hl }
  end
  self.parts[#self.parts + 1] = text
  self.len = self.len + #text
  self.w = self.w + util.width(text)
  return self
end

function Line:append(other)
  for _, h in ipairs(other.hls) do
    self.hls[#self.hls + 1] = { h[1] + self.len, h[2] + self.len, h[3] }
  end
  for _, p in ipairs(other.parts) do
    self.parts[#self.parts + 1] = p
  end
  self.len = self.len + other.len
  self.w = self.w + other.w
  return self
end

function Line:text()
  return table.concat(self.parts)
end

local Panel = {}
Panel.__index = Panel

local M = {}

function M.new(view)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].swapfile = false
  vim.bo[buf].modifiable = false
  pcall(api.nvim_buf_set_name, buf, string.format("commithistory://%d/panel", view.id))
  vim.bo[buf].filetype = "commithistory"
  local self = setmetatable({ view = view, buf = buf, rows = {} }, Panel)
  self:_keymaps()
  return self
end

function Panel:_keymaps()
  local km = config.options.keymaps
  local view = self.view
  local function map(mode, lhs, fn, desc)
    if lhs then
      vim.keymap.set(mode, lhs, fn, { buffer = self.buf, nowait = true, silent = true, desc = "CommitHistory: " .. desc })
    end
  end
  map("n", km.select, function()
    self:on_select()
  end, "Select commit or open file")
  map("x", km.select, function()
    self:on_select_visual()
  end, "Combine the selected commits")
  map("n", "<2-LeftMouse>", function()
    self:on_select()
  end, "Select commit or open file")
  map("n", km.next_file, function()
    view:next_file(1)
  end, "Next file")
  map("n", km.prev_file, function()
    view:next_file(-1)
  end, "Previous file")
  map("n", km.refresh, function()
    view:reload()
  end, "Refresh")
  map("n", km.close, function()
    view:close()
  end, "Close")
  map("n", km.info, function()
    local row = self:row_at_cursor()
    if row and row.type == "node" then
      view:show_info(row.id)
    end
  end, "Commit details")
  map("n", km.open_file, function()
    local row = self:row_at_cursor()
    if row and row.type == "file" then
      view:open_in_previous_tab(row.index)
    end
  end, "Open file in the previous tab")
  map("n", km.help, function()
    view:help()
  end, "Help")
end

function Panel:row_at_cursor()
  local win = self.view.panel_win
  if not api.nvim_win_is_valid(win) then
    return nil
  end
  return self.rows[api.nvim_win_get_cursor(win)[1]]
end

function Panel:on_select()
  local row = self:row_at_cursor()
  if not row then
    return
  end
  if row.type == "node" then
    local node = self.view.model and self.view.model.nodes[row.id]
    if node and node.kind == "base" then
      util.notify("That's the Piper base of the stack; select a commit or Local changes above it")
      return
    end
    self.view:select({ row.id })
  elseif row.type == "file" then
    self.view:open_file(row.index)
  end
end

function Panel:on_select_visual()
  local l1, l2 = vim.fn.line("v"), vim.fn.line(".")
  if l1 > l2 then
    l1, l2 = l2, l1
  end
  api.nvim_feedkeys(api.nvim_replace_termcodes("<Esc>", true, false, true), "nx", false)
  local ids = {}
  for lnum = l1, l2 do
    local row = self.rows[lnum]
    if row and row.type == "node" then
      ids[#ids + 1] = row.id
    end
  end
  if #ids > 0 then
    self.view:select(ids)
  end
end

function Panel:_focus(pred)
  local win = self.view.panel_win
  if not api.nvim_win_is_valid(win) then
    return
  end
  for lnum, row in pairs(self.rows) do
    if pred(row) then
      api.nvim_win_set_cursor(win, { lnum, 0 })
      return
    end
  end
end

function Panel:focus_node(id)
  self:_focus(function(row)
    return row.type == "node" and row.id == id
  end)
end

function Panel:focus_file(index)
  self:_focus(function(row)
    return row.type == "file" and row.index == index
  end)
end

function Panel:_node_glyph(node)
  local icons = config.options.icons
  if node.kind == "wdir" then
    return icons.wdir, "CommitHistoryLocal"
  elseif node.kind == "base" then
    return icons.base, "CommitHistoryBase"
  elseif node.id == self.view.model.current then
    return icons.current, "CommitHistoryCurrent"
  end
  return icons.commit, "CommitHistoryCommit"
end

function Panel:_node_text(l, node, width, selected)
  local icons = config.options.icons
  local right = new_line()
  local title, title_hl
  if node.kind == "wdir" then
    local n = #node.changes
    title = "Local changes"
    title_hl = n > 0 and "CommitHistoryLocal" or "CommitHistoryDim"
    right:add(n > 0 and util.plural(n, "file") or "clean", "CommitHistoryDim")
  elseif node.kind == "base" then
    title = node.base.label
    title_hl = "CommitHistoryBase"
  else
    local c = node.commit
    title = c.title ~= "" and c.title or c.id:sub(1, 12)
    title_hl = selected and "CommitHistorySelectedTitle" or nil
    local function badge(text, hl)
      right:add((right.len > 0 and " " or "") .. text, hl)
    end
    if c.badges.lgtm then
      badge(icons.lgtm, "CommitHistoryLgtm")
    end
    if c.badges.mailed then
      badge(icons.mailed, "CommitHistoryMailed")
    end
    if c.badges.comments and c.badges.comments > 0 then
      badge(icons.comments .. c.badges.comments, "CommitHistoryComments")
    end
  end
  local avail = width - l.w - 1 - (right.w > 0 and right.w + 1 or 0)
  l:add(util.truncate(title, math.max(avail, 4)), title_hl)
  if right.w > 0 then
    l:add(string.rep(" ", math.max(width - l.w - right.w - 1, 1)))
    l:append(right)
  end
end

function Panel:_render_commits(push, width)
  local view, model = self.view, self.view.model
  local icons = config.options.icons
  local selected_set = view.selection and view.selection.set or {}
  push(new_line():add(" Commits", "CommitHistorySection"), { type = "section" })
  local rows = model:graph(function(node)
    return (self:_node_glyph(node))
  end)
  local max_cells = 0
  for _, r in ipairs(rows) do
    max_cells = math.max(max_cells, #r.cells)
  end
  for _, r in ipairs(rows) do
    local l = new_line()
    local node = r.kind == "node" and model.nodes[r.id] or nil
    local selected = node and selected_set[r.id] or false
    l:add(selected and icons.selected or " ", selected and "CommitHistorySelected" or nil)
    local glyph_hl = node and select(2, self:_node_glyph(node)) or nil
    for i = 1, max_cells do
      local cell = r.cells[i] or " "
      if node and i == 2 * r.col - 1 then
        l:add(cell, glyph_hl)
      else
        l:add(cell, "CommitHistoryGraph")
      end
    end
    if node then
      self:_node_text(l, node, width, selected)
      push(l, { type = "node", id = r.id })
    else
      push(l, { type = "connector" })
    end
  end
end

function Panel:_render_files(push, width)
  local view = self.view
  local sel = view.selection
  local icons = config.options.icons
  local header = new_line():add(" Files", "CommitHistorySection")
  if not sel then
    push(header, { type = "section" })
    push(new_line():add("   Select a commit with " .. (config.options.keymaps.select or "<CR>"), "CommitHistoryDim"))
    return
  end
  local count = string.format(" (%d)", #sel.files)
  header:add(" · ", "CommitHistoryDim")
  header:add(util.truncate(view:selection_summary(), math.max(width - header.w - util.width(count) - 1, 4)))
  header:add(count, "CommitHistoryDim")
  push(header, { type = "section" })
  if #sel.files == 0 then
    push(new_line():add("   No changes", "CommitHistoryDim"))
    return
  end
  for i, entry in ipairs(sel.files) do
    local l = new_line()
    local active = view.active == i
    l:add(active and icons.active_file or " ", active and "CommitHistorySelected" or nil)
    l:add(" ")
    l:add(entry.status, "CommitHistoryStatus" .. (entry.status == "?" and "U" or entry.status))
    l:add(" ")
    local dir, name = util.split_path(view:display_path(entry.path))
    l:add(util.truncate(name, math.max(width - l.w - 1, 4)), active and "CommitHistorySelectedTitle" or nil)
    local rest = width - l.w - 1
    if entry.source and rest > 4 then
      local source = view:display_path(entry.source)
      local source_dir, source_name = util.split_path(source)
      l:add(util.truncate(" ← " .. (source_dir == dir and source_name or source), rest), "CommitHistoryDim")
      rest = width - l.w - 1
    end
    if dir ~= "" and rest > 6 then
      l:add("  ")
      l:add(util.truncate_left(dir, rest - 2), "CommitHistoryFileDir")
    end
    push(l, { type = "file", index = i })
  end
end

function Panel:render()
  local view = self.view
  local win = view.panel_win
  if not (win and api.nvim_win_is_valid(win) and api.nvim_buf_is_valid(self.buf)) then
    return
  end
  local width = api.nvim_win_get_width(win)
  local out, rows = {}, {}
  local function push(l, row)
    out[#out + 1] = l
    rows[#out] = row or { type = "blank" }
  end
  if view.error then
    push(new_line():add(" Couldn't load the stack:", "ErrorMsg"))
    for _, msg in ipairs(vim.split(view.error, "\n", { trimempty = true })) do
      push(new_line():add(" " .. util.truncate(msg, width - 2), "ErrorMsg"))
    end
    push(new_line())
  end
  if not view.model then
    if not view.error then
      push(new_line():add(" Loading…", "CommitHistoryDim"))
    end
  else
    if view.common ~= "" then
      push(new_line():add(" " .. util.truncate_left(view.common .. "/", width - 2), "CommitHistoryDim"))
      push(new_line())
    end
    self:_render_commits(push, width)
    push(new_line())
    self:_render_files(push, width)
  end
  local lines = {}
  for i, l in ipairs(out) do
    lines[i] = l:text()
  end
  vim.bo[self.buf].modifiable = true
  api.nvim_buf_set_lines(self.buf, 0, -1, false, lines)
  vim.bo[self.buf].modifiable = false
  api.nvim_buf_clear_namespace(self.buf, ns, 0, -1)
  for i, l in ipairs(out) do
    for _, h in ipairs(l.hls) do
      api.nvim_buf_set_extmark(self.buf, ns, i - 1, h[1], { end_col = h[2], hl_group = h[3] })
    end
  end
  self.rows = rows
end

return M
