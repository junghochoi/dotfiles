local uv = vim.uv

local Store = {}
Store.__index = Store

local M = {}

---Content cache keyed by (revision, path). Revisions are immutable, so entries never go stale.
function M.new(adapter, dir)
  return setmetatable({ adapter = adapter, dir = dir, index = {}, inflight = {} }, Store)
end

function Store:_rev_dir(rev)
  return self.dir .. "/" .. rev
end

function Store:_index(rev)
  local idx = self.index[rev]
  if idx then
    return idx
  end
  idx = {}
  local dir = self:_rev_dir(rev)
  local f = io.open(dir .. "/.index.json", "r")
  if f then
    local ok, data = pcall(vim.json.decode, f:read("*a"))
    f:close()
    if ok and type(data) == "table" then
      idx = data
    end
    local now = os.time()
    uv.fs_utime(dir, now, now)
  end
  self.index[rev] = idx
  return idx
end

function Store:_save(rev)
  local dir = self:_rev_dir(rev)
  local tmp = dir .. "/.index.json.tmp"
  local f = io.open(tmp, "w")
  if not f then
    return
  end
  f:write(vim.json.encode(self.index[rev]))
  f:close()
  uv.fs_rename(tmp, dir .. "/.index.json")
end

function Store:known(rev, path)
  return self:_index(rev)[path] ~= nil
end

---Fetches whichever of `paths` aren't cached yet; `cb(err)` runs once all are known.
function Store:ensure(rev, paths, priority, cb)
  local idx = self:_index(rev)
  local inflight = self.inflight[rev] or {}
  self.inflight[rev] = inflight
  local need, fresh, seen = 0, {}, {}
  local first_err
  local function one_done(err)
    first_err = first_err or err
    need = need - 1
    if need == 0 then
      cb(first_err)
    end
  end
  for _, p in ipairs(paths) do
    if idx[p] == nil and not seen[p] then
      seen[p] = true
      need = need + 1
      if inflight[p] then
        table.insert(inflight[p], one_done)
      else
        inflight[p] = { one_done }
        fresh[#fresh + 1] = p
      end
    end
  end
  if need == 0 then
    return cb(nil)
  end
  if #fresh == 0 then
    return
  end
  local dest = self:_rev_dir(rev)
  vim.fn.mkdir(dest, "p")
  local function finish(batch, err)
    if not err then
      for _, p in ipairs(batch) do
        idx[p] = uv.fs_stat(dest .. "/" .. p) ~= nil
      end
      self:_save(rev)
    end
    for _, p in ipairs(batch) do
      local waiters = inflight[p] or {}
      inflight[p] = nil
      for _, w in ipairs(waiters) do
        w(err)
      end
    end
  end
  local batches = { fresh }
  if self.adapter.fetch_per_path then
    batches = vim.tbl_map(function(p)
      return { p }
    end, fresh)
  end
  for _, batch in ipairs(batches) do
    self.adapter:fetch(rev, batch, dest, priority, function(err)
      finish(batch, err)
    end)
  end
end

---@return string? data nil when the path doesn't exist in rev
function Store:read(rev, path)
  if not self:_index(rev)[path] then
    return nil
  end
  local f = io.open(self:_rev_dir(rev) .. "/" .. path, "rb")
  if not f then
    return nil
  end
  local data = f:read("*a")
  f:close()
  return data
end

function M.prune(dir, max_age_days)
  if not max_age_days or max_age_days <= 0 then
    return
  end
  local handle = uv.fs_scandir(dir)
  if not handle then
    return
  end
  local cutoff = os.time() - max_age_days * 86400
  while true do
    local name, kind = uv.fs_scandir_next(handle)
    if not name then
      break
    end
    if kind == "directory" then
      local path = dir .. "/" .. name
      local stat = uv.fs_stat(path)
      if stat and stat.mtime.sec < cutoff then
        vim.fn.delete(path, "rf")
      end
    end
  end
end

return M
