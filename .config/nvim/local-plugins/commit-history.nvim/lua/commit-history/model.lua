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
---@field title string
---@field cl? string
---@field time? integer
---@field current boolean
---@field badges { lgtm: boolean, mailed: boolean, comments?: integer }
---@field changes CommitHistory.Change[]

---@class CommitHistory.Base
---@field id string
---@field label string
---@field title? string

---@class CommitHistory.StackData
---@field commits CommitHistory.Commit[]
---@field base CommitHistory.Base
---@field current string

---@class CommitHistory.Entry
---@field path string
---@field status "A"|"M"|"D"|"R"|"C"|"?"
---@field source? string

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

---@param data CommitHistory.StackData
---@param wdir_changes CommitHistory.Change[]
function M.new(data, wdir_changes)
  local self = setmetatable({ base = data.base, current = data.current, nodes = {} }, Model)
  for _, c in ipairs(data.commits) do
    self.nodes[c.id] = {
      id = c.id,
      kind = "commit",
      parent = c.parent,
      commit = c,
      changes = c.changes or {},
      change_map = change_map(c.changes),
    }
  end
  if not self.nodes[data.base.id] then
    self.nodes[data.base.id] = { id = data.base.id, kind = "base", base = data.base, changes = {}, change_map = {} }
  end
  self.nodes[WDIR] = {
    id = WDIR,
    kind = "wdir",
    parent = data.current,
    changes = wdir_changes or {},
    change_map = change_map(wdir_changes),
  }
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
  local out = {}
  for _, entry in ipairs(entries) do
    if not dropped[entry] then
      out[#out + 1] = entry
    end
  end
  table.sort(out, function(a, b)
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
  else
    after = self:resolve(spec.after, entry.path)
  end
  return { before = before, after = after, before_path = entry.source or entry.path, after_path = entry.path }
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
      local paths = {}
      for _, ch in ipairs(node.changes) do
        if node.kind == "commit" and ch.status ~= "D" then
          paths[#paths + 1] = ch.path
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
      if #paths > 0 then
        plan[#plan + 1] = { rev = node.id, paths = paths, distance = math.abs(i - anchor) }
      end
    end
  end
  if #base_paths > 0 then
    plan[#plan + 1] = { rev = self.base.id, paths = base_paths, distance = 0.5 }
  end
  table.sort(plan, function(a, b)
    return a.distance < b.distance
  end)
  return plan
end

---All paths touched anywhere in the stack, including copy sources.
function Model:all_paths()
  local paths, seen = {}, {}
  for _, node in pairs(self.nodes) do
    for _, ch in ipairs(node.changes) do
      for _, p in ipairs({ ch.path, ch.source }) do
        if p and not seen[p] then
          seen[p] = true
          paths[#paths + 1] = p
        end
      end
    end
  end
  return paths
end

return M
