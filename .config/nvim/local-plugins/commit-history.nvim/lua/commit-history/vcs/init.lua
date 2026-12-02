local M = {}

---Each backend module exposes `find_root(dir)` and `new(root)`; the nearest root wins.
---An adapter instance implements:
---  load(opts, cb)                       cb(err, CommitHistory.StackData)
---  status(cb)                           cb(err, CommitHistory.Change[], CommitHistory.WdirState)  working copy vs current commit
---  fetch(rev, paths, dest, priority, cb) writes `dest/<path>` for each path present in rev
---  describe(rev, cb)                    cb(err, { author, date, description })
---  resolve?(path, mark, cb)             optional: marks or unmarks `path` resolved in the VCS merge state
---and may set `fetch_per_path = true` when fetch runs one process per path, so the store asks for paths one at a time.
M.backends = { "fig", "jj" }

function M.detect(dir)
  local best, best_root
  for _, name in ipairs(M.backends) do
    local backend = require("commit-history.vcs." .. name)
    local root = backend.find_root(dir)
    if root and (not best_root or #root > #best_root) then
      best, best_root = backend, root
    end
  end
  return best and best.new(best_root) or nil
end

return M
