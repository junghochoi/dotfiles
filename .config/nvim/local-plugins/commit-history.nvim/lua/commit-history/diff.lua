local api = vim.api
local config = require("commit-history.config")
local util = require("commit-history.util")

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
  local self = setmetatable({ view = view, blobs = {}, lru = {}, clock = 0, token = 0, mapped = {} }, Diff)
  local prefix = string.format("commithistory://%d/", view.id)
  self.empty = { scratch(prefix .. "empty-before", {}), scratch(prefix .. "empty-after", {}) }
  self.msg = { scratch(prefix .. "message-before", {}), scratch(prefix .. "message-after", {}) }
  for _, buf in ipairs(vim.list_extend(vim.list_slice(self.empty), self.msg)) do
    self:_buffer_keymaps(buf, true)
  end
  return self
end

function Diff:_buffer_keymaps(buf, owned)
  if not owned and self.mapped[buf] then
    return
  end
  local km = config.options.keymaps
  local view = self.view
  local maps = {
    { km.next_file, function() view:next_file(1) end, "Next file" },
    { km.prev_file, function() view:next_file(-1) end, "Previous file" },
  }
  if owned then
    maps[#maps + 1] = { km.close, function() view:close() end, "Close" }
    maps[#maps + 1] = { km.refresh, function() view:reload() end, "Refresh" }
  end
  local lhs_list = {}
  for _, m in ipairs(maps) do
    if m[1] then
      vim.keymap.set("n", m[1], m[2], { buffer = buf, nowait = true, silent = true, desc = "CommitHistory: " .. m[3] })
      lhs_list[#lhs_list + 1] = m[1]
    end
  end
  if not owned then
    self.mapped[buf] = lhs_list
  end
end

function Diff:_drop_maps(keep)
  for buf, lhs_list in pairs(self.mapped) do
    if buf ~= keep then
      if api.nvim_buf_is_valid(buf) then
        for _, lhs in ipairs(lhs_list) do
          pcall(vim.keymap.del, "n", lhs, { buffer = buf })
        end
      end
      self.mapped[buf] = nil
    end
  end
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
  for _, win in ipairs({ self.view.before_win, self.view.after_win }) do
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
      if api.nvim_buf_is_valid(buf) then
        pcall(api.nvim_buf_delete, buf, { force = true })
      end
      excess = excess - 1
    end
  end
end

function Diff:_blob_buf(rev, path, data)
  local key = rev .. "\0" .. path
  self.clock = self.clock + 1
  local buf = self.blobs[key]
  if buf and api.nvim_buf_is_valid(buf) then
    self.lru[key] = self.clock
    return buf
  end
  local lines = to_lines(data)
  if not lines then
    return nil, "binary"
  end
  buf = scratch(string.format("commithistory://%d/%s/%s", self.view.id, rev:sub(1, 12), path), lines)
  if #data <= config.options.max_highlight_bytes then
    local ft = vim.filetype.match({ filename = path, buf = buf })
    if ft then
      vim.bo[buf].filetype = ft
    end
  end
  self:_buffer_keymaps(buf, true)
  self.blobs[key] = buf
  self.lru[key] = self.clock
  self:_evict()
  return buf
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
  self:_buffer_keymaps(buf, false)
  return buf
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

function Diff:_winbars(labels)
  local view = self.view
  local function bar(tag, hl, text)
    return string.format("%%#%s# %s %%* %s", hl, tag, util.escape_statusline(text or ""))
  end
  if api.nvim_win_is_valid(view.before_win) then
    vim.wo[view.before_win].winbar = bar("BEFORE", "CommitHistoryWinbarBefore", labels.before)
  end
  if api.nvim_win_is_valid(view.after_win) then
    vim.wo[view.after_win].winbar = bar("AFTER", "CommitHistoryWinbarAfter", labels.after)
  end
end

function Diff:_display(before_buf, after_buf, labels, diff)
  local view = self.view
  local bw, aw = view.before_win, view.after_win
  if not (api.nvim_win_is_valid(bw) and api.nvim_win_is_valid(aw)) then
    return
  end
  for _, win in ipairs({ bw, aw }) do
    api.nvim_win_call(win, function()
      vim.cmd("diffoff")
    end)
  end
  api.nvim_win_set_buf(bw, before_buf)
  api.nvim_win_set_buf(aw, after_buf)
  self:_drop_maps(after_buf)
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
  if diff then
    api.nvim_win_call(aw, function()
      if vim.fn.diff_hlID(1, 1) == 0 then
        pcall(vim.cmd, "normal! ]c")
      end
    end)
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
  if key and key == self.shown_key then
    return self:update_labels(labels)
  end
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
    self:_display(before_buf, after_buf, labels, true)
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
      if pending > 0 then
        return
      end
      if first_err then
        if token == self.token then
          self:_message("Couldn't load: " .. first_err, "", labels)
        end
        return
      end
      render()
    end)
  end
end

function Diff:close()
  self:_drop_maps(nil)
  local bufs = vim.tbl_values(self.blobs)
  vim.list_extend(bufs, self.empty)
  vim.list_extend(bufs, self.msg)
  for _, buf in ipairs(bufs) do
    if api.nvim_buf_is_valid(buf) then
      pcall(api.nvim_buf_delete, buf, { force = true })
    end
  end
  self.blobs = {}
end

return M
