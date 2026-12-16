local api = vim.api
local config = require("commit-history.config")
local conflict = require("commit-history.conflict")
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
  if not side then
    return "nil"
  end
  return side.kind .. ":" .. (side.rev or "") .. ":" .. (side.path or "")
end

local function merge_key(msides)
  if msides.mode == "snapshot" then
    return "merge:snapshot:" .. side_key(msides.local_side) .. "|" .. side_key(msides.snapshot)
  end
  return "merge:blobs:"
    .. side_key(msides.ours)
    .. "|"
    .. side_key(msides.local_side)
    .. "|"
    .. side_key(msides.theirs)
    .. "|"
    .. side_key(msides.base)
end

local function in_view_tab(win)
  local tab = api.nvim_win_get_tabpage(win)
  for _, view in pairs(M.views) do
    if view.tab == tab then
      return true
    end
  end
  return false
end

local function scrub_winbar(win)
  if
    api.nvim_win_is_valid(win)
    and vim.startswith(vim.wo[win].winbar, "%#CommitHistory")
    and not in_view_tab(win)
  then
    vim.wo[win].winbar = ""
  end
end

local winbar_guard = false

local function guard_winbars()
  if winbar_guard then
    return
  end
  winbar_guard = true
  local group = api.nvim_create_augroup("CommitHistoryWinbarGuard", { clear = true })
  api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    callback = function(ev)
      for _, win in ipairs(vim.fn.win_findbuf(ev.buf)) do
        scrub_winbar(win)
      end
    end,
  })
  api.nvim_create_autocmd("WinEnter", {
    group = group,
    callback = function()
      scrub_winbar(api.nvim_get_current_win())
    end,
  })
end

local function current_view()
  local tab = api.nvim_get_current_tabpage()
  for _, view in pairs(M.views) do
    if view.tab == tab and view:valid() then
      return view
    end
  end
end

function M.open()
  highlights.setup()
  guard_winbars()
  job.max_jobs = config.options.max_jobs
  local current = current_view()
  if current then
    current:reload()
    return current
  end
  local dir = start_dir()
  local adapter = vcs.detect(dir)
  if not adapter then
    util.notify("No Fig or jj repository found at " .. dir, WARN)
    return nil
  end
  for _, view in pairs(M.views) do
    if view.root == adapter.root and view:valid() then
      view:reload()
      api.nvim_set_current_tabpage(view.tab)
      return view
    end
  end
  next_id = next_id + 1
  local self = setmetatable({
    id = next_id,
    adapter = adapter,
    root = adapter.root,
    common = "",
    conflict_counts = {},
  }, View)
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
      if self.diff and self.diff.rebuilding then
        return
      end
      local win = tonumber(ev.match)
      if win == self.panel_win or (self.diff and self.diff:is_pane(win)) then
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
    and self.diff ~= nil
    and self.diff:valid()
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
  local data, changes, state, err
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
      self:_apply(data, changes, state)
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
  self.adapter:status(function(e, c, s)
    err = err or e
    changes, state = c, s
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
  if self.data.working_copy then
    return self:reload()
  end
  if self.loading then
    self.reload_queued = true
    return
  end
  self.adapter:status(function(err, changes, state)
    if err or not self:valid() then
      return
    end
    self.diff:sync()
    local active_path = self:_active_path()
    local chain = self.selection and self.selection.chain
    self:_set_model(Model.new(self.data, changes, state))
    self:_select(chain or self:_default_selection(), { keep_path = active_path, preserve = chain ~= nil })
    self:_prefetch()
  end)
end

function View:_set_model(model)
  self.model = model
end

local function selection_common(files)
  local paths = {}
  for _, f in ipairs(files) do
    paths[#paths + 1] = f.path
    if f.source then
      paths[#paths + 1] = f.source
    end
  end
  return util.common_dir(paths)
end

function View:_apply(data, changes, state)
  self.diff:sync()
  local old_model, old_sel = self.model, self.selection
  local active_path = self:_active_path()
  self.data = data
  self:_set_model(Model.new(data, changes, state))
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
  local wdir = model.nodes[WDIR]
  if wdir and #wdir.changes > 0 then
    return { WDIR }
  end
  local current = model.nodes[model.current]
  if current and current.kind == "commit" then
    local parent = model.nodes[current.parent]
    if
      current.id == model.wc
      and #current.changes == 0
      and not current.commit.conflict
      and parent
      and parent.kind == "commit"
    then
      return { parent.id }
    end
    return { model.current }
  end
  return { wdir and WDIR or model.current }
end

function View:_active_path()
  local sel = self.selection
  local entry = sel and self.active and sel.files[self.active]
  return entry and entry.path or self.kept_path
end

function View:_conflict_scope_key(path)
  local sel = self.selection
  local after = sel and sel.spec and sel.spec.after or ""
  if after == self.model.wc then
    after = WDIR
  end
  return after .. "\0" .. path
end

function View:conflict_count(path)
  if not self.model then
    return nil
  end
  return self.conflict_counts[self:_conflict_scope_key(path)]
end

function View:set_conflict_count(path, count)
  if not self.model then
    return
  end
  local k = self:_conflict_scope_key(path)
  if self.conflict_counts[k] ~= count then
    self.conflict_counts[k] = count
    self.panel:render()
  end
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
  local prev = self.selection and self.selection.spec
  local prev_active = self.selection and self.active and self.selection.files[self.active]
  local same_spec = prev ~= nil and prev.before == spec.before and prev.after == spec.after
  local was_conflict = prev_active and prev_active.conflict
  local keep_view = opts.preserve and opts.keep_path ~= nil and index == nil and same_spec and not was_conflict
  if not index and not keep_view and #files > 0 then
    index = 1
  end
  self.selection = { chain = chain, spec = spec, files = files, set = set }
  self.common = selection_common(files)
  self.active = index
  self.kept_path = keep_view and opts.keep_path or nil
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

function View:select_range(top, bottom)
  if not self.model then
    return
  end
  local chain, err = self.model:range(top, bottom)
  if not chain then
    util.notify(err, WARN)
    return
  end
  self:_select(chain, {})
end

function View:_show(index, on_ready)
  local entry = self.selection.files[index]
  if entry.conflict then
    local msides = self.model:merge_sides(self.selection.spec, entry)
    self.diff:show_merge(msides, function(split_meta)
      return self:_merge_labels(entry, msides, split_meta)
    end, merge_key(msides), on_ready)
    return
  end
  local sides = self.model:sides(self.selection.spec, entry)
  self.diff:show(sides, self:_labels(entry), side_key(sides.before) .. "|" .. side_key(sides.after))
end

function View:open_file(index, on_ready)
  if not (self.selection and self.selection.files[index]) then
    return
  end
  self.active = index
  self.panel:render()
  self:_show(index, on_ready)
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

function View:cycle_layout()
  if self.diff then
    self.diff:cycle_layout()
  end
end

function View:toggle_unified()
  if self.diff then
    self.diff:toggle_unified()
  end
end

function View:_with_target_file(index, fn)
  local files = self.selection and self.selection.files
  if not files then
    return
  end
  local target = index or self.active
  if not (target and files[target]) then
    return
  end
  if target ~= self.active then
    self:open_file(target, fn)
    return
  end
  if self.diff.merge_state and self.diff.merge_state.path == files[target].path then
    fn()
  end
end

function View:jump_conflict(delta, index)
  self:_with_target_file(index, function()
    self.diff:jump_conflict(delta)
  end)
end

function View:choose_all_conflicts(target, index)
  self:_with_target_file(index, function()
    self.diff:choose_all_conflicts(target)
  end)
end

function View:toggle_resolve(index)
  if not (self.selection and self.model) then
    return
  end
  if not self.adapter.resolve then
    util.notify("In jj, saving the file without conflict markers resolves it")
    return
  end
  if self.selection.spec.after ~= WDIR then
    util.notify("Select Local changes to mark or unmark conflicts resolved", WARN)
    return
  end
  local target = index or self.active
  local entry = target and self.selection.files[target]
  local path, mark
  if entry then
    if not entry.conflict and not entry.resolved then
      util.notify("Not a conflicted file: " .. self:display_path(entry.path), WARN)
      return
    end
    path = entry.path
    mark = entry.conflict == true
  else
    local ms = self.model.state.mergestate
    local resolved_paths = {}
    for p, f in pairs(ms and ms.files or {}) do
      if f.state == "r" then
        resolved_paths[#resolved_paths + 1] = p
      end
    end
    if #resolved_paths == 1 then
      path = resolved_paths[1]
      mark = false
    else
      return
    end
  end
  local abs = self.root .. "/" .. path
  local remaining = 0
  if mark then
    local buf = vim.fn.bufnr(abs)
    if buf ~= -1 and api.nvim_buf_is_loaded(buf) then
      if vim.bo[buf].modified then
        api.nvim_buf_call(buf, function()
          vim.cmd("silent write")
        end)
      end
      remaining = #conflict.parse(api.nvim_buf_get_lines(buf, 0, -1, false))
    elseif vim.uv.fs_stat(abs) then
      local f = io.open(abs, "rb")
      if f then
        local text = f:read("*a") or ""
        f:close()
        remaining = #conflict.parse(vim.split(text:gsub("\r\n", "\n"), "\n", { plain = true }))
      end
    end
  end
  self.adapter:resolve(path, mark, function(err)
    if err then
      util.notify(err, vim.log.levels.ERROR)
      return
    end
    if mark and remaining > 0 then
      util.notify(
        string.format(
          "Marked resolved (%s still in file; press %s to unmark)",
          util.plural(remaining, "conflict marker"),
          config.options.keymaps.toggle_resolve or "-"
        ),
        WARN
      )
    end
    self:refresh_status()
  end)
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
  local label = id and self:_title(id) or "?"
  local node = self.model.nodes[id]
  if node and node.kind == "commit" then
    local c = node.commit
    if c.cl then
      label = label .. " (" .. c.cl .. ")"
    end
    if c.obsolete then
      label = label .. " [obsolete]"
    elseif c.orphan then
      label = label .. " [orphan]"
    elseif c.conflict then
      label = label .. " [conflict]"
    end
  end
  return label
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
    if spec.after == self.model.wc then
      after = after .. " (editable)"
    end
    if n > 1 then
      after = after .. " + " .. util.plural(n - 1, "earlier commit")
    end
  end
  if entry then
    before = before .. "  ·  " .. self:display_path(entry.source or entry.path)
    after = after .. "  ·  " .. self:display_path(entry.path)
    if entry.conflict then
      after = after .. "  ·  unresolved conflict"
    end
  end
  return { before = before, after = after }
end

function View:_merge_side_desc(info, fallback)
  if not info or not info.rev then
    return fallback
  end
  local rev_desc = self.model.nodes[info.rev] and self:_rev_label(info.rev) or info.rev:sub(1, 10)
  if info.label then
    return info.label .. ": " .. rev_desc
  end
  return rev_desc
end

function View:_merge_labels(entry, msides, split_meta)
  local base_labels = self:_labels(entry)
  local local_label = base_labels.after
  local ours, theirs, base
  if msides.mode == "snapshot" then
    local p = self:display_path(entry.path)
    ours = (split_meta and split_meta.ours_label or "Current side") .. "  ·  " .. p
    theirs = (split_meta and split_meta.theirs_label or "Incoming side") .. "  ·  " .. p
    base = (split_meta and split_meta.base_label or "Common ancestor") .. "  ·  " .. p
  else
    ours = self:_merge_side_desc(msides.ours_info, "Current changes")
      .. "  ·  "
      .. self:display_path(msides.ours_path or entry.path)
    theirs = self:_merge_side_desc(msides.theirs_info, "Incoming changes")
      .. "  ·  "
      .. self:display_path(msides.theirs_path or entry.path)
    base = self:_merge_side_desc(msides.base_info, "Common ancestor")
      .. "  ·  "
      .. self:display_path(msides.base_path or entry.path)
  end
  return {
    ours = ours,
    local_label = local_label,
    theirs = theirs,
    base = base,
  }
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
    field("Change", c.short_change_id)
    field("Commit", c.id:sub(1, 12))
    field("Author", info.author)
    field("Date", info.date)
    local status = {}
    if id == self.model.wc then
      status[#status + 1] = "working copy (@)"
    end
    if c.obsolete then
      status[#status + 1] = "obsolete (rewritten; kept because a descendant depends on it)"
    elseif c.orphan then
      status[#status + 1] = "orphan (its parent was rewritten; hg evolve moves it)"
    end
    if c.conflict then
      status[#status + 1] = "unresolved conflicts"
    end
    if c.badges.upload then
      status[#status + 1] = "needs upload"
    end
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

local function join_keys(...)
  local out = {}
  for i = 1, select("#", ...) do
    local k = select(i, ...)
    if k then
      out[#out + 1] = k
    end
  end
  return #out > 0 and table.concat(out, "  ") or nil
end

function View:help()
  local km = config.options.keymaps
  local rows = {
    { km.select, "select a commit / open the file under the cursor" },
    { km.select and ("V " .. km.select), "combine the highlighted commits into one diff" },
    { km.next_file, "next file" },
    { km.prev_file, "previous file" },
    { "]c  [c", "next / previous hunk" },
    { km.toggle_unified, "toggle unified / side-by-side diff" },
    { "do", "revert a hunk (in the working copy pane)" },
    { km.info, "commit details" },
    { km.open_file, "open the file in the previous tab" },
    { km.refresh, "refresh" },
    { km.close, "close" },
  }
  local merge_rows = {
    { join_keys(km.next_conflict, km.prev_conflict), "next / previous conflict marker" },
    { join_keys(km.conflict_ours, km.conflict_theirs, km.conflict_base), "choose OURS / THEIRS / BASE for conflict" },
    { join_keys(km.conflict_all, km.conflict_none), "choose all sides / delete conflict" },
    { join_keys(km.conflict_ours_all, km.conflict_theirs_all, km.conflict_base_all), "choose OURS / THEIRS / BASE for whole file" },
    { join_keys(km.conflict_all_all, km.conflict_none_all), "choose all sides / delete all in file" },
    { join_keys(km.diffget_ours, km.diffget_theirs, km.diffget_base), "obtain diff hunk from OURS / THEIRS / BASE" },
    { km.cycle_layout, "cycle merge layout (3-way, mixed, 4-way, 1-way)" },
    { km.toggle_resolve, "mark / unmark file resolved (Fig)" },
  }
  local lines = { "Commit History", "" }
  for _, r in ipairs(rows) do
    if r[1] then
      lines[#lines + 1] = string.format("  %-14s %s", r[1], r[2])
    end
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Merge Conflicts"
  lines[#lines + 1] = ""
  for _, r in ipairs(merge_rows) do
    if r[1] then
      lines[#lines + 1] = string.format("  %-26s %s", r[1], r[2])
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
