local M = {}

---Backends are tried in order; each module exposes `find_root(dir)` and `new(root)`.
---An adapter instance implements:
---  load(opts, cb)                       cb(err, CommitHistory.StackData)
---  status(cb)                           cb(err, CommitHistory.Change[])  working copy vs current commit
---  fetch(rev, paths, dest, priority, cb) writes `dest/<path>` for each path present in rev
---  describe(rev, cb)                    cb(err, { author, date, description })
M.backends = { "fig" }

function M.detect(dir)
  for _, name in ipairs(M.backends) do
    local backend = require("commit-history.vcs." .. name)
    local root = backend.find_root(dir)
    if root then
      return backend.new(root)
    end
  end
  return nil
end

return M
