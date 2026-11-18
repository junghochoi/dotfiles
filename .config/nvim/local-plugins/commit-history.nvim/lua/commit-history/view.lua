local api = vim.api
local config = require("commit-history.config")
local util = require("commit-history.util")
local vcs = require("commit-history.vcs")
local job = require("commit-history.job")
local Store = require("commit-history.store")
local Model = require("commit-history.model")
local Panel = require("commit-history.panel")
local Diff = require("commit-history.diff")
local highlights = require("commit-history.highlights")

local WDIR = Model.WDIR
local WARN = vim.log.levels.WARN

local View = {}
View.__index = View

local M = {}

M.views = {}
local next_id = 0

local function start_dir()
  local name = api.nvim_buf_get_name(0)
  if vim.bo.buftype == "" and name ~= "" and not name:match("^%a[%w+.-]*://") then
    return vim.fs.dirname(name)
  end
  return vim.fn.getcwd()
end

local function side_key(side)
  return side.kind .. ":" .. (side.rev or "") .. ":" .. (side.path or "")
end

function M.open()
  highlights.setup()
  job.max_jobs = config.options.max_jobs
  local dir = start_dir()
  local adapter = vcs.detect(dir)
  if not adapter then
    util.notify("No Fig repository found at " .. dir, WARN)
    return nil
  end
  for _, view in pairs(M.views) do
    if view.root == adapter.root and view:valid() then
      api.nvim_set_current_tabpage(view.tab)
      view:reload()
      return view
    end
  end
  next_id = next_id + 1
  local self = setmetatable({ id = next_id, adapter = adapter, root = adapter.root, common = "" }, View)
  M.views[self.id] = self
  self.store = Store.new(adapter, config.options.cache.dir)
  self:_layout()
  self.panel = Panel.new(self)
  self.diff = Diff.new(self)
  api.nvim_win_set_buf(self.panel_win, self.panel.buf)
  self.diff:message("", "", nil)
  self:_window_options()
  self:_autocmds()
  self.panel:render()
  self:reload()
  local cache = config.options.cache
  vim.defer_fn(function()
    Store.prune(cache.dir, cache.max_age_days)
  end, 5000)
  return self
end

function View:_layout()
  vim.cmd("tabnew")
  self.tab = api.nvim_get_current_tabpage()
  self.placeholder = api.nvim_get_current_buf()
  self.after_win = api.nvim_get_current_win()
  vim.cmd("aboveleft vsplit")
  self.before_win = api.nvim_get_current_win()
  vim.cmd("topleft vsplit")
  self.panel_win = api.nvim_get_current_win()
end

function View:_window_options()
  local win = self.panel_win
  local wo = vim.wo[win]
  wo.number = false
  wo.relativenumber = false
  wo.signcolumn = "no"
  wo.foldcolumn = "0"
  wo.statuscolumn = ""
  wo.colorcolumn = ""
  wo.wrap = false
  wo.list = false
  wo.spell = false
  wo.cursorline = true
  wo.winfixwidth = true
  wo.winbar = "%#CommitHistoryHeader# Commit History %*%#CommitHistoryDim#"
    .. util.escape_statusline(vim.fs.basename(self.root))
    .. "%*"
  api.nvim_win_set_width(win, config.options.panel_width)
  vim.cmd("wincmd =")
  self.panel_width = api.nvim_win_get_width(win)
  local ph = self.placeholder
  if
    ph
    and api.nvim_buf_is_valid(ph)
    and #vim.fn.win_findbuf(ph) == 0
    and api.nvim_buf_get_name(ph) == ""
    and not vim.bo[ph].modified
  then
    pcall(api.nvim_buf_delete, ph, {})
  end
  api.nvim_set_current_win(win)
end

function View:_autocmds()
  local group = api.nvim_create_augroup("CommitHistoryView" .. self.id, { clear = true })
  self.augroup = group
  api.nvim_create_autocmd("TabClosed", {
    group = group,
    callback = function()
      if not api.nvim_tabpage_is_valid(self.tab) then
        self:close()
      end
    end,
  })
  api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(ev)
      local win = tonumber(ev.match)
      if win == self.panel_win or win == self.before_win or win == self.after_win then
        vim.schedule(function()
          self:close()
        end)
      end
    end,
  })
  api.nvim_create_autocmd("BufWritePost", {
    group = group,
    callback = function(ev)
      if vim.startswith(vim.fs.normalize(ev.match), self.root .. "/") then
        self:_schedule_status()
      end
    end,
  })
  api.nvim_create_autocmd({ "FocusGained", "TabEnter" }, {
    group = group,
    callback = function()
      if api.nvim_get_current_tabpage() == self.tab then
        self:_maybe_reload()
      end
    end,
  })
  api.nvim_create_autocmd({ "WinResized", "VimResized" }, {
    group = group,
    callback = function()
      if self:valid() then
        local width = api.nvim_win_get_width(self.panel_win)
        if width ~= self.panel_width then
          self.panel_width = width
          self.panel:render()
        end
      end
    end,
  })
end

function View:valid()
  return not self.closed
    and api.nvim_tabpage_is_valid(self.tab)
    and api.nvim_win_is_valid(self.panel_win)
    and api.nvim_win_is_valid(self.before_win)
    and api.nvim_win_is_valid(self.after_win)
end

function View:reload()
  if self.closed then
    return
  end
  if self.loading then
    self.reload_queued = true
    return
  end
  self.loading = true
  self.last_reload = vim.uv.now()
  local data, changes, err
  local pending = 2
  local function done()
    pending = pending - 1
    if pending > 0 then
      return
    end
    self.loading = false
    if not self:valid() then
      return
    end
    self.error = err
    if err then
      self.panel:render()
    else
      self:_apply(data, changes)
    end
    if self.reload_queued then
      self.reload_queued = false
      self:reload()
    end
  end
  self.adapter:load({ stack = config.options.stack }, function(e, d)
    err = err or e
    data = d
    done()
  end)
  self.adapter:status(function(e, c)
    err = err or e
    changes = c
    done()
  end)
end

function View:_maybe_reload()
  if self.last_reload and vim.uv.now() - self.last_reload < 2000 then
    return
  end
  self:reload()
end

function View:_schedule_status()
  if not self.status_timer then
    self.status_timer = vim.uv.new_timer()
  end
  self.status_timer:stop()
  self.status_timer:start(150, 0, vim.schedule_wrap(function()
    self:refresh_status()
  end))
end

function View:refresh_status()
  if self.closed or not self.data then
    return
  end
  if self.loading then
    self.reload_queued = true
    return
  end
  self.adapter:status(function(err, changes)
    if err or not self:valid() then
      return
    end
    local active_path = self:_active_path()
    local chain = self.selection and self.selection.chain
    self:_set_model(Model.new(self.data, changes))
    self:_select(chain or self:_default_selection(), { keep_path = active_path, preserve = chain ~= nil })
    self:_prefetch()
  end)
end

function View:_set_model(model)
  self.model = model
  self.common = util.common_dir(model:all_paths())
end

function View:_apply(data, changes)
  local old_model, old_sel = self.model, self.selection
  local active_path = self:_active_path()
  self.data = data
  self:_set_model(Model.new(data, changes))
  local ids = old_sel and old_model and self:_remap(old_model, old_sel.chain)
  if ids then
    self:_select(ids, { keep_path = active_path, preserve = true })
  else
    self:_select(self:_default_selection(), { focus = true })
  end
  self:_prefetch()
end

function View:_remap(old_model, chain)
  local by_change = {}
  for id, node in pairs(self.model.nodes) do
    if node.kind == "commit" and node.commit.change_id then
      by_change[node.commit.change_id] = id
    end
  end
  local ids = {}
  for _, id in ipairs(chain) do
    if self.model.nodes[id] then
      ids[#ids + 1] = id
    else
      local old = old_model.nodes[id]
      local new_id = old and old.commit and old.commit.change_id and by_change[old.commit.change_id]
      if not new_id then
        return nil
      end
      ids[#ids + 1] = new_id
    end
  end
  return ids
end

function View:_default_selection()
  local model = self.model
  if #model.nodes[WDIR].changes > 0 then
    return { WDIR }
  end
  local current = model.nodes[model.current]
  if current and current.kind == "commit" then
    return { model.current }
  end
  return { WDIR }
end

function View:_active_path()
  local sel = self.selection
  local entry = sel and self.active and sel.files[self.active]
  return entry and entry.path or nil
end

function View:_select(ids, opts)
  opts = opts or {}
  local chain, err = self.model:chain(ids)
  if not chain then
    if opts.preserve then
      return self:_select(self:_default_selection(), { focus = true })
    end
    util.notify(err, WARN)
    return false
  end
  local spec = self.model:spec(chain)
  local files = self.model:files(spec)
  local set = {}
  for _, id in ipairs(chain) do
    set[id] = true
  end
  local index
  if opts.keep_path then
    for i, f in ipairs(files) do
      if f.path == opts.keep_path then
        index = i
        break
      end
    end
  end
  local keep_view = opts.preserve and opts.keep_path ~= nil and index == nil
  if not index and not keep_view and #files > 0 then
    index = 1
  end
  self.selection = { chain = chain, spec = spec, files = files, set = set }
  self.active = index
  self.panel:render()
  if opts.focus then
    self.panel:focus_node(chain[1])
  end
  if index then
    self:_show(index)
  elseif not keep_view then
    local msg = (#chain == 1 and chain[1] == WDIR) and "No local changes" or "No changes"
    self.diff:message(msg, "", self:_labels(nil))
  end
  return true
end

function View:select(ids)
  if self.model then
    self:_select(ids, {})
  end
end

function View:_show(index)
  local entry = self.selection.files[index]
  local sides = self.model:sides(self.selection.spec, entry)
  self.diff:show(sides, self:_labels(entry), side_key(sides.before) .. "|" .. side_key(sides.after))
end

function View:open_file(index)
  if not (self.selection and self.selection.files[index]) then
    return
  end
  self.active = index
  self.panel:render()
  self:_show(index)
end

function View:next_file(delta)
  local files = self.selection and self.selection.files
  if not files or #files == 0 then
    return
  end
  local index = ((self.active or (delta > 0 and 0 or 1)) - 1 + delta) % #files + 1
  self:open_file(index)
  self.panel:focus_file(index)
end

function View:_prefetch()
  for i, item in ipairs(self.model:prefetch_plan()) do
    self.store:ensure(item.rev, item.paths, -i, function() end)
  end
end

function View:display_path(path)
  local common = self.common
  if common ~= "" and path:sub(1, #common + 1) == common .. "/" then
    return path:sub(#common + 2)
  end
  return path
end

function View:_title(id)
  local node = self.model.nodes[id]
  if not node then
    return id:sub(1, 12)
  elseif node.kind == "wdir" then
    return "Local changes"
  elseif node.kind == "base" then
    return node.base.label
  end
  return node.commit.title ~= "" and node.commit.title or id:sub(1, 12)
end

function View:_rev_label(id)
  if id == WDIR then
    return "Working copy"
  end
  local node = self.model.nodes[id]
  if node and node.kind == "commit" and node.commit.cl then
    return self:_title(id) .. " (" .. node.commit.cl .. ")"
  end
  return id and self:_title(id) or "?"
end

function View:selection_summary()
  local chain = self.selection.chain
  local n = #chain
  local has_wdir = chain[1] == WDIR
  if n == 1 then
    return self:_title(chain[1])
  elseif has_wdir then
    return "Local changes + " .. util.plural(n - 1, "commit")
  end
  return util.plural(n, "commit") .. " combined"
end

function View:_labels(entry)
  local sel = self.selection
  if not sel then
    return { before = "", after = "" }
  end
  local spec, n = sel.spec, #sel.chain
  local before = self:_rev_label(spec.before)
  local before_node = self.model.nodes[spec.before]
  if before_node and before_node.kind == "commit" then
    before = "parent: " .. before
  end
  local after
  if spec.after == WDIR then
    after = "Working copy (editable)"
    if n > 1 then
      after = after .. " + " .. util.plural(n - 1, "commit")
    end
  else
    after = self:_rev_label(spec.after)
    if n > 1 then
      after = after .. " + " .. util.plural(n - 1, "earlier commit")
    end
  end
  if entry then
    before = before .. "  ·  " .. self:display_path(entry.source or entry.path)
    after = after .. "  ·  " .. self:display_path(entry.path)
  end
  return { before = before, after = after }
end

local function float(lines, id)
  vim.lsp.util.open_floating_preview(lines, "", { border = "rounded", focus_id = id, max_width = 100 })
end

function View:show_info(id)
  local node = self.model and self.model.nodes[id]
  if not node then
    return
  end
  if node.kind == "wdir" then
    return float({
      "Local changes (uncommitted)",
      "",
      "On top of: " .. self:_rev_label(node.parent),
      util.plural(#node.changes, "changed file"),
    }, "commit-history-info")
  elseif node.kind == "base" then
    return float({ node.base.label, "", node.base.title or "" }, "commit-history-info")
  end
  local c = node.commit
  self.adapter:describe(id, function(err, info)
    if err then
      return util.notify(err, vim.log.levels.ERROR)
    end
    if not self:valid() or api.nvim_get_current_win() ~= self.panel_win then
      return
    end
    local lines = {}
    local function field(name, value)
      if value and value ~= "" then
        lines[#lines + 1] = string.format("%-7s %s", name, value)
      end
    end
    field("CL", c.cl)
    field("Commit", c.id:sub(1, 12))
    field("Author", info.author)
    field("Date", info.date)
    local status = {}
    if c.badges.mailed then
      status[#status + 1] = "mailed"
    end
    if c.badges.lgtm then
      status[#status + 1] = "LGTM"
    end
    if c.badges.comments and c.badges.comments > 0 then
      status[#status + 1] = util.plural(c.badges.comments, "unresolved comment")
    end
    field("Status", table.concat(status, ", "))
    field("Files", tostring(#node.changes))
    lines[#lines + 1] = ""
    vim.list_extend(lines, vim.split(vim.trim(info.description), "\n"))
    float(lines, "commit-history-info")
  end)
end

function View:help()
  local km = config.options.keymaps
  local rows = {
    { km.select, "select a commit / open the file under the cursor" },
    { km.select and ("V " .. km.select), "combine the highlighted commits into one diff" },
    { km.next_file, "next file" },
    { km.prev_file, "previous file" },
    { "]c  [c", "next / previous hunk" },
    { "do", "revert a hunk (in the working copy pane)" },
    { km.info, "commit details" },
    { km.open_file, "open the file in the previous tab" },
    { km.refresh, "refresh" },
    { km.close, "close" },
  }
  local lines = { "Commit History", "" }
  for _, r in ipairs(rows) do
    if r[1] then
      lines[#lines + 1] = string.format("  %-9s %s", r[1], r[2])
    end
  end
  float(lines, "commit-history-help")
end

function View:open_in_previous_tab(index)
  local entry = self.selection and self.selection.files[index]
  if not entry then
    return
  end
  local abs = self.root .. "/" .. entry.path
  if not vim.uv.fs_stat(abs) then
    util.notify("Not in the working copy: " .. self:display_path(entry.path), WARN)
    return
  end
  local prev = vim.fn.tabpagenr("#")
  if prev > 0 and prev ~= vim.fn.tabpagenr() then
    vim.cmd(prev .. "tabnext")
  else
    vim.cmd("tabnew")
  end
  vim.cmd("edit " .. vim.fn.fnameescape(abs))
end

function View:close()
  if self.closed then
    return
  end
  self.closed = true
  M.views[self.id] = nil
  pcall(api.nvim_del_augroup_by_id, self.augroup)
  if self.status_timer then
    self.status_timer:stop()
    self.status_timer:close()
    self.status_timer = nil
  end
  if api.nvim_tabpage_is_valid(self.tab) then
    if #api.nvim_list_tabpages() == 1 then
      vim.cmd("tabnew")
    end
    pcall(vim.cmd, api.nvim_tabpage_get_number(self.tab) .. "tabclose!")
  end
  if self.diff then
    self.diff:close()
  end
  if self.panel and api.nvim_buf_is_valid(self.panel.buf) then
    pcall(api.nvim_buf_delete, self.panel.buf, { force = true })
  end
end

return M
