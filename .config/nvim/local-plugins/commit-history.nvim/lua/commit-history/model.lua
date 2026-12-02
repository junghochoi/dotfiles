local M = {}

M.WDIR = "wdir"
local WDIR = M.WDIR

---@class CommitHistory.Change
---@field path string repository-root-relative path
---@field status "A"|"M"|"D"|"?"
---@field source? string copy or rename source

---@class CommitHistory.Commit
---@field id string
---@field parent? string
---@field rev? integer
---@field change_id? string identifier that survives amends
---@field short_change_id? string change id as the VCS displays it, when users refer to commits by it (jj)
---@field title string
---@field cl? string
---@field time? integer
---@field current boolean
---@field badges { lgtm: boolean, mailed: boolean, comments?: integer, upload?: boolean }
---@field obsolete? boolean rewritten, still visible because a descendant depends on it
---@field orphan? boolean descends from an obsolete commit
---@field conflict? boolean the commit itself holds unresolved conflicts (jj)
---@field conflicts? string[] paths with unresolved conflicts in this commit (jj)
---@field changes CommitHistory.Change[]

---@class CommitHistory.WdirState
---@field unresolved table<string, boolean> paths with unresolved merge conflicts
---@field unresolved_count integer
---@field label? string e.g. "evolve in progress"
---@field hint? string how to finish the interrupted operation
---@field mergestate? table

---@class CommitHistory.Base
---@field id string
---@field label string
---@field title? string

---@class CommitHistory.StackData
---@field commits CommitHistory.Commit[]
---@field base CommitHistory.Base
---@field current string
---@field working_copy? string commit that is the working copy (jj's @); there is no Local changes node then

---@class CommitHistory.Entry
---@field path string
---@field status "A"|"M"|"D"|"R"|"C"|"?"
---@field source? string
---@field conflict? boolean
---@field resolved? boolean

---@class CommitHistory.Side
---@field kind "blob"|"wdir"|"absent"
---@field rev? string
---@field path? string

local Model = {}
Model.__index = Model

local function change_map(changes)
  local map = {}
  for _, ch in ipairs(changes or {}) do
    map[ch.path] = ch
  end
  return map
end

local function conflict_map(paths)
  local map = {}
  for _, p in ipairs(paths or {}) do
    map[p] = true
  end
  return map
end

---@param data CommitHistory.StackData
---@param wdir_changes CommitHistory.Change[]
---@param state? CommitHistory.WdirState
function M.new(data, wdir_changes, state)
  local self = setmetatable({
    base = data.base,
    current = data.current,
    wc = data.working_copy,
    nodes = {},
    state = state or { unresolved = {}, unresolved_count = 0 },
  }, Model)
  for _, c in ipairs(data.commits) do
    self.nodes[c.id] = {
      id = c.id,
      kind = "commit",
      parent = c.parent,
      commit = c,
      changes = c.changes or {},
      change_map = change_map(c.changes),
      conflicts = conflict_map(c.conflicts),
      conflict_list = c.conflicts or {},
    }
  end
  if not self.nodes[data.base.id] then
    self.nodes[data.base.id] = { id = data.base.id, kind = "base", base = data.base, changes = {}, change_map = {} }
  end
  if not self.wc then
    self.nodes[WDIR] = {
      id = WDIR,
      kind = "wdir",
      parent = data.current,
      changes = wdir_changes or {},
      change_map = change_map(wdir_changes),
    }
  end
  self:_order()
  return self
end

function Model:_order()
  local nodes = self.nodes
  local children, roots = {}, {}
  for id, node in pairs(nodes) do
    local p = node.parent
    if p and nodes[p] then
      children[p] = children[p] or {}
      table.insert(children[p], id)
    else
      roots[#roots + 1] = id
    end
  end
  local function rank(id)
    local node = nodes[id]
    if node.kind == "wdir" then
      return -math.huge
    end
    return node.commit and node.commit.rev or 0
  end
  local function newest_first(a, b)
    local ra, rb = rank(a), rank(b)
    if ra ~= rb then
      return ra > rb
    end
    return a < b
  end
  table.sort(roots, function(a, b)
    local ba, bb = nodes[a].kind == "base", nodes[b].kind == "base"
    if ba ~= bb then
      return bb
    end
    return newest_first(a, b)
  end)
  local order, seen = {}, {}
  local function visit(id)
    if seen[id] then
      return
    end
    seen[id] = true
    local kids = children[id]
    if kids then
      table.sort(kids, newest_first)
      for _, k in ipairs(kids) do
        visit(k)
      end
    end
    order[#order + 1] = id
  end
  for _, r in ipairs(roots) do
    visit(r)
  end
  self.order = order
end

---Lays out the stack as a top-down graph, children above parents.
---@param glyph fun(node: table): string single-cell node symbol
---@return table[] rows `{kind="node", id, cells, col}` or `{kind="connector", cells}`
function Model:graph(glyph)
  local nodes = self.nodes
  local lanes, n = {}, 0
  local rows = {}
  for _, id in ipairs(self.order) do
    local node = nodes[id]
    local hits = {}
    for l = 1, n do
      if lanes[l] == id then
        hits[#hits + 1] = l
      end
    end
    local col = hits[1]
    if not col then
      for l = 1, n do
        if not lanes[l] then
          col = l
          break
        end
      end
      if not col then
        n = n + 1
        col = n
      end
      lanes[col] = false
    end
    if #hits > 1 then
      local last = hits[#hits]
      local is_hit = {}
      for _, h in ipairs(hits) do
        is_hit[h] = true
      end
      local cells = {}
      for l = 1, n do
        local cell
        if l == col then
          cell = "├"
        elseif l == last then
          cell = "╯"
        elseif l > col and l < last then
          cell = is_hit[l] and "┴" or (lanes[l] and "┼" or "─")
        else
          cell = lanes[l] and "│" or " "
        end
        cells[#cells + 1] = cell
        cells[#cells + 1] = (l >= col and l < last) and "─" or " "
      end
      rows[#rows + 1] = { kind = "connector", cells = cells }
      for k = 2, #hits do
        lanes[hits[k]] = false
      end
    end
    local cells = {}
    for l = 1, n do
      if l == col then
        cells[#cells + 1] = glyph(node)
      else
        cells[#cells + 1] = lanes[l] and "│" or " "
      end
      cells[#cells + 1] = " "
    end
    rows[#rows + 1] = { kind = "node", id = id, cells = cells, col = col }
    local p = node.parent
    lanes[col] = (p and nodes[p]) and p or false
    while n > 0 and not lanes[n] do
      n = n - 1
    end
  end
  return rows
end

---Validates that the selected ids form one line of history.
---@param ids string[]
---@return string[]? chain newest first
---@return string? err
function Model:chain(ids)
  local set, count = {}, 0
  for _, id in ipairs(ids) do
    local node = self.nodes[id]
    if node and (node.kind == "commit" or node.kind == "wdir") and not set[id] then
      set[id] = true
      count = count + 1
    end
  end
  if count == 0 then
    return nil, "Nothing to compare in that selection"
  end
  local has_child = {}
  for id in pairs(set) do
    local p = self.nodes[id].parent
    if p and set[p] then
      if has_child[p] then
        return nil, "Selection branches; pick rows on a single line of history"
      end
      has_child[p] = true
    end
  end
  local tip
  for id in pairs(set) do
    if not has_child[id] then
      if tip then
        return nil, "Selection isn't a single line of history"
      end
      tip = id
    end
  end
  local chain, id = {}, tip
  while id and set[id] do
    chain[#chain + 1] = id
    id = self.nodes[id].parent
  end
  if #chain ~= count then
    return nil, "Selection isn't a single line of history"
  end
  return chain
end

---@param chain string[] newest first
function Model:spec(chain)
  local oldest = self.nodes[chain[#chain]]
  return { chain = chain, before = oldest.parent, after = chain[1] }
end

---The line of history from `top` down to `bottom`, skipping side branches in between.
---@return string[]? chain newest first
---@return string? err
function Model:range(top, bottom)
  local chain, id = {}, top
  while id do
    local node = self.nodes[id]
    if not node or node.kind == "base" then
      break
    end
    chain[#chain + 1] = id
    if id == bottom then
      return chain
    end
    id = node.parent
  end
  return nil, "Those rows aren't on one line of history"
end

---Net file changes between `spec.before` and `spec.after`.
---@return CommitHistory.Entry[]
function Model:files(spec)
  local hist, order = {}, {}
  for i = #spec.chain, 1, -1 do
    local node = self.nodes[spec.chain[i]]
    for _, ch in ipairs(node.changes) do
      local h = hist[ch.path]
      if not h then
        h = {}
        hist[ch.path] = h
        order[#order + 1] = ch.path
      end
      h[#h + 1] = ch
    end
  end
  local entries, by_path = {}, {}
  for _, path in ipairs(order) do
    local h = hist[path]
    local first, last = h[1], h[#h]
    local existed = first.status == "M" or first.status == "D"
    local exists = last.status ~= "D"
    local status
    if existed and exists then
      status = "M"
    elseif exists then
      status = (#h == 1 and first.status == "?") and "?" or "A"
    elseif existed then
      status = "D"
    end
    if status then
      local entry = { path = path, status = status }
      if status == "A" and first.status == "A" and first.source then
        entry.source = first.source
      end
      entries[#entries + 1] = entry
      by_path[path] = entry
    end
  end
  local dropped = {}
  for _, entry in ipairs(entries) do
    if entry.source then
      local src = by_path[entry.source]
      if src and src.status == "D" then
        entry.status = "R"
        dropped[src] = true
      else
        entry.status = "C"
      end
    end
  end
  local after_node = self.nodes[spec.after]
  local unresolved
  if spec.after == WDIR then
    unresolved = self.state.unresolved
  elseif after_node and after_node.conflicts then
    unresolved = after_node.conflicts
  else
    unresolved = {}
  end
  local ms_files = (spec.after == WDIR and self.state.mergestate and self.state.mergestate.files) or {}
  local out, seen = {}, {}
  for _, entry in ipairs(entries) do
    if not dropped[entry] then
      entry.conflict = unresolved[entry.path] or nil
      if not entry.conflict and ms_files[entry.path] and ms_files[entry.path].state == "r" then
        entry.resolved = true
      end
      seen[entry.path] = true
      out[#out + 1] = entry
    end
  end
  for path in pairs(unresolved) do
    if not seen[path] then
      out[#out + 1] = { path = path, status = "M", conflict = true }
    end
  end
  table.sort(out, function(a, b)
    local ca, cb = a.conflict == true, b.conflict == true
    if ca ~= cb then
      return ca
    end
    return a.path < b.path
  end)
  return out
end

---Where the content of `path` at `rev` lives: the last stack commit that touched it, the base, or the working copy.
---@return CommitHistory.Side
function Model:resolve(rev, path)
  if rev == WDIR then
    local ch = self.nodes[WDIR].change_map[path]
    if ch and ch.status == "D" then
      return { kind = "absent" }
    end
    return { kind = "wdir", path = path }
  end
  local id = rev
  while id do
    local node = self.nodes[id]
    if not node or node.kind == "wdir" then
      break
    end
    if node.kind == "base" then
      return { kind = "blob", rev = id, path = path }
    end
    if node.conflicts and node.conflicts[path] then
      return { kind = "blob", rev = id, path = path }
    end
    local ch = node.change_map[path]
    if ch then
      if ch.status == "D" then
        return { kind = "absent" }
      end
      return { kind = "blob", rev = id, path = path }
    end
    id = node.parent
  end
  return { kind = "blob", rev = id or rev, path = path }
end

---@param entry CommitHistory.Entry
function Model:sides(spec, entry)
  local before
  if entry.status == "A" or entry.status == "?" then
    before = { kind = "absent" }
  else
    before = self:resolve(spec.before, entry.source or entry.path)
  end
  local after
  if entry.status == "D" then
    after = { kind = "absent" }
  elseif spec.after == self.wc then
    after = { kind = "wdir", path = entry.path }
  else
    after = self:resolve(spec.after, entry.path)
  end
  return { before = before, after = after, before_path = entry.source or entry.path, after_path = entry.path }
end

---@param entry CommitHistory.Entry
function Model:merge_sides(spec, entry)
  if spec.after == WDIR then
    local ms = self.state.mergestate
    local mf = ms and ms.files and ms.files[entry.path] or {}
    local ours_path = mf.ours_path or entry.source or entry.path
    local theirs_path = mf.theirs_path or entry.path
    local base_path = mf.base_path or entry.path
    local ours, theirs, base
    if ms and ms.ours then
      ours = mf.ours_absent and { kind = "absent" } or { kind = "blob", rev = ms.ours.rev, path = ours_path }
    else
      ours = self:resolve(spec.before, ours_path)
    end
    if ms and ms.theirs then
      theirs = mf.theirs_absent and { kind = "absent" } or { kind = "blob", rev = ms.theirs.rev, path = theirs_path }
    else
      theirs = { kind = "absent" }
    end
    if mf.base_rev then
      base = { kind = "blob", rev = mf.base_rev, path = base_path }
    else
      base = { kind = "absent" }
    end
    return {
      mode = "blobs",
      ours = ours,
      local_side = { kind = "wdir", path = entry.path },
      theirs = theirs,
      base = base,
      ours_info = ms and ms.ours or (spec.before and { rev = spec.before } or nil),
      theirs_info = ms and ms.theirs or nil,
      base_info = mf.base_rev and { rev = mf.base_rev } or nil,
      ours_path = ours_path,
      theirs_path = theirs_path,
      base_path = base_path,
      after_path = entry.path,
    }
  end
  local local_side = spec.after == self.wc and { kind = "wdir", path = entry.path } or self:resolve(spec.after, entry.path)
  return {
    mode = "snapshot",
    local_side = local_side,
    snapshot = { kind = "blob", rev = spec.after .. "-conflict", path = entry.path },
    after_path = entry.path,
  }
end

---One batch per commit plus one for the base; enough to serve every diff without further fetches.
---@return { rev: string, paths: string[] }[]
function Model:prefetch_plan()
  local index = {}
  for i, id in ipairs(self.order) do
    index[id] = i
  end
  local anchor = index[self.current] or 1
  local plan, base_paths, base_seen, first_seen = {}, {}, {}, {}
  local function want_base(path)
    if not base_seen[path] then
      base_seen[path] = true
      base_paths[#base_paths + 1] = path
    end
  end
  for i = #self.order, 1, -1 do
    local node = self.nodes[self.order[i]]
    if node.kind == "commit" or node.kind == "wdir" then
      local paths, path_seen = {}, {}
      for _, ch in ipairs(node.changes) do
        if node.kind == "commit" and node.id ~= self.wc and ch.status ~= "D" then
          paths[#paths + 1] = ch.path
          path_seen[ch.path] = true
        end
        if first_seen[ch.path] == nil then
          first_seen[ch.path] = ch.status
          if ch.status ~= "A" and ch.status ~= "?" then
            want_base(ch.path)
          end
        end
        if ch.source then
          want_base(ch.source)
        end
      end
      if node.kind == "commit" and node.conflict_list and #node.conflict_list > 0 then
        local dist = math.abs(i - anchor)
        plan[#plan + 1] = { rev = node.id .. "-conflict", paths = vim.list_slice(node.conflict_list), distance = dist }
        if node.id ~= self.wc then
          for _, p in ipairs(node.conflict_list) do
            if not path_seen[p] then
              paths[#paths + 1] = p
              path_seen[p] = true
            end
          end
        end
      end
      if #paths > 0 then
        plan[#plan + 1] = { rev = node.id, paths = paths, distance = math.abs(i - anchor) }
      end
    end
  end
  if #base_paths > 0 then
    plan[#plan + 1] = { rev = self.base.id, paths = base_paths, distance = 0.5 }
  end
  local ms = self.state.mergestate
  if ms and self.state.unresolved_count > 0 then
    local extra = {}
    local function add_rev_path(rev, path)
      if rev and path then
        extra[rev] = extra[rev] or {}
        extra[rev][path] = true
      end
    end
    for path in pairs(self.state.unresolved) do
      local mf = ms.files and ms.files[path] or {}
      if ms.ours and not mf.ours_absent then
        add_rev_path(ms.ours.rev, mf.ours_path or path)
      end
      if ms.theirs and not mf.theirs_absent then
        add_rev_path(ms.theirs.rev, mf.theirs_path or path)
      end
      if mf.base_rev then
        add_rev_path(mf.base_rev, mf.base_path or path)
      end
    end
    for rev, pmap in pairs(extra) do
      plan[#plan + 1] = { rev = rev, paths = vim.tbl_keys(pmap), distance = 0.1 }
    end
  end
  table.sort(plan, function(a, b)
    return a.distance < b.distance
  end)
  return plan
end

return M
