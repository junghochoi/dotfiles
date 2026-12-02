local config = require("commit-history.config")
local job = require("commit-history.job")

local FS, RS, LS, KS = "\31", "\30", "\29", "\28"
local F, R, L, K = [["\x1f"]], [["\x1e"]], [["\x1d"]], [["\x1c"]]

local LOG_TEMPLATE = table.concat({
  "commit_id",
  "parents.map(|p| p.commit_id()).join(" .. L .. ")",
  "change_id",
  "change_id.shortest(8)",
  [[if(current_working_copy, "1")]],
  [[if(immutable, "1")]],
  [[if(conflict, "1")]],
  [[committer.timestamp().format("%s")]],
  "description.first_line()",
  "local_bookmarks.map(|b| b.name() ++ " .. K .. [[ ++ if(b.synced(), "", "1")).join(]] .. L .. ")",
  [[if(is_piper_repo, if(is_mailed, "1"))]],
  [[if(is_piper_repo, if(is_lgtm, "1"))]],
  [[if(is_piper_repo, unresolved_comments)]],
  [[if(is_piper_repo, if(submitted, submitted_change_number))]],
  [[if(immutable, "", self.diff().files().map(|e| e.status() ++ ]] .. K .. " ++ e.source().path() ++ " .. K .. " ++ e.path()).join(" .. L .. "))",
  [[if(immutable, "", if(conflict, conflicted_files.map(|e| e.path()).join(]] .. L .. [[), ""))]],
}, " ++ " .. F .. " ++ ") .. " ++ " .. R

local DESCRIBE_TEMPLATE = table.concat({
  [[author.name() ++ " <" ++ author.email() ++ ">"]],
  [[author.timestamp().local().format("%Y-%m-%d %H:%M %z")]],
  "description",
}, " ++ " .. F .. " ++ ")

local STATUS_MAP = { modified = "M", added = "A", removed = "D", copied = "A", renamed = "A" }

local Jj = {}
Jj.__index = Jj

local M = {}

function M.find_root(dir)
  return vim.fs.root(dir, ".jj")
end

function M.new(root)
  return setmetatable({ name = "jj", root = root, cmd = config.options.jj.cmd, fetch_per_path = true }, Jj)
end

local function failure(res)
  local msg = vim.trim(res.stderr or "")
  if msg == "" then
    msg = "jj exited with code " .. tostring(res.code)
  end
  return msg
end

local function split(s, sep)
  if not s or s == "" then
    return {}
  end
  return vim.split(s, sep, { plain = true, trimempty = true })
end

local function by_path(a, b)
  return a.path < b.path
end

---Renames become an add with a source plus a delete of the source, the shape Fig reports and the model folds back into R.
local function parse_changes(s)
  local changes, seen, renamed = {}, {}, {}
  local function add(path, status, source)
    if path ~= "" and not seen[path] then
      seen[path] = true
      changes[#changes + 1] = { path = path, status = status, source = source }
    end
  end
  for _, item in ipairs(split(s, LS)) do
    local f = vim.split(item, KS, { plain = true })
    local status, source, path = f[1], f[2] or "", f[3] or ""
    local copied = (status == "copied" or status == "renamed") and source ~= "" and source ~= path
    add(path, STATUS_MAP[status] or "M", copied and source or nil)
    if copied and status == "renamed" then
      renamed[#renamed + 1] = source
    end
  end
  for _, source in ipairs(renamed) do
    add(source, "D")
  end
  table.sort(changes, by_path)
  return changes
end

local function parse_cl(s)
  for _, item in ipairs(split(s, LS)) do
    local name, unsynced = item:match("^(.-)" .. KS .. "(.*)$")
    if name and name:match("^cl/%d+$") then
      return name, unsynced == "1"
    end
  end
  return nil, false
end

---@return CommitHistory.Commit[] commits mutable commits, newest first
---@return table[] immutables
function M.parse_log(out)
  local records = split(out, RS)
  local commits, immutables = {}, {}
  for i, rec in ipairs(records) do
    local f = vim.split(rec, FS, { plain = true })
    if #f >= 15 then
      local cl, needs_upload = parse_cl(f[10])
      local entry = {
        id = f[1],
        parent = split(f[2], LS)[1],
        rev = #records - i + 1,
        change_id = f[3] ~= "" and f[3] or nil,
        short_change_id = f[4] ~= "" and f[4] or nil,
        current = f[5] == "1",
        conflict = f[7] == "1",
        time = tonumber(f[8]),
        title = f[9] ~= "" and f[9] or "(no description set)",
        cl = cl,
        badges = {
          mailed = f[11] == "1",
          lgtm = f[12] == "1",
          comments = tonumber(f[13]),
          upload = needs_upload,
        },
        piper = f[14] ~= "" and f[14] or nil,
      }
      if f[6] == "1" then
        immutables[#immutables + 1] = entry
      else
        entry.changes = parse_changes(f[15])
        local cfiles = split(f[16], LS)
        table.sort(cfiles)
        if #cfiles > 0 then
          entry.conflicts = cfiles
        end
        commits[#commits + 1] = entry
      end
    end
  end
  return commits, immutables
end

local function pick_base(commits, immutables)
  local by_id, ids = {}, {}
  for _, b in ipairs(immutables) do
    by_id[b.id] = b
  end
  for _, c in ipairs(commits) do
    ids[c.id] = true
  end
  for _, c in ipairs(commits) do
    if c.parent and not ids[c.parent] then
      return by_id[c.parent] or { id = c.parent, title = "" }
    end
  end
  return immutables[1]
end

---Only `load` snapshots the working copy; every other command reads commits by id and skips it.
function Jj:_run(args, opts, cb)
  local cmd = { self.cmd, "--no-pager", "--color=never" }
  if not opts.snapshot then
    cmd[#cmd + 1] = "--ignore-working-copy"
  end
  vim.list_extend(cmd, args)
  job.run(cmd, { cwd = self.root, priority = opts.priority, text = opts.text }, cb)
end

local function stack_revset(mode)
  local around = mode == "ancestors" and "::@" or "::@ | @::"
  return string.format("((%s) & mutable()) | @ | heads(::@ & immutable())", around)
end

function Jj:load(opts, cb)
  local args = { "log", "--no-graph", "-r", stack_revset(opts.stack), "-T", LOG_TEMPLATE }
  self:_run(args, { snapshot = true, priority = 100 }, function(res)
    if res.code ~= 0 then
      return cb(failure(res))
    end
    local ok, commits, immutables = pcall(M.parse_log, res.stdout)
    if not ok then
      return cb("couldn't parse jj log output: " .. tostring(commits))
    end
    local base_entry = pick_base(commits, immutables)
    if not base_entry then
      return cb("couldn't determine the base revision of the stack")
    end
    local current
    for _, c in ipairs(commits) do
      if c.current then
        current = c.id
      end
    end
    cb(nil, {
      commits = commits,
      current = current or base_entry.id,
      working_copy = current,
      base = {
        id = base_entry.id,
        title = base_entry.title,
        label = base_entry.piper and ("Piper " .. base_entry.piper) or ("base " .. base_entry.id:sub(1, 12)),
      },
    })
  end)
end

---The working copy is the `@` commit, so there is never anything outside it.
function Jj:status(cb)
  vim.schedule(function()
    cb(nil, {}, { unresolved = {}, unresolved_count = 0 })
  end)
end

local function fileset(path)
  return 'root-file:"' .. path:gsub('[\\"]', "\\%0") .. '"'
end

function Jj:fetch(rev, paths, dest, priority, cb)
  if #paths == 0 then
    return cb(nil)
  end
  local snapshot_rev = rev:match("^(.*)%-conflict$")
  local pending, first_err = #paths, nil
  for _, path in ipairs(paths) do
    local args = { "file", "show" }
    if snapshot_rev then
      args[#args + 1] = "--config=ui.conflict-marker-style=snapshot"
    end
    vim.list_extend(args, { "-r", snapshot_rev or rev, "--", fileset(path) })
    self:_run(args, { priority = priority, text = false }, function(res)
      if res.code == 0 then
        local target = dest .. "/" .. path
        vim.fn.mkdir(vim.fs.dirname(target), "p")
        local f, err = io.open(target, "wb")
        if f then
          f:write(res.stdout or "")
          f:close()
        else
          first_err = first_err or err
        end
      elseif not (res.stderr or ""):find("No such path", 1, true) then
        first_err = first_err or failure(res)
      end
      pending = pending - 1
      if pending == 0 then
        cb(first_err)
      end
    end)
  end
end

function Jj:describe(rev, cb)
  self:_run({ "log", "--no-graph", "-r", rev, "-T", DESCRIBE_TEMPLATE }, { priority = 100 }, function(res)
    if res.code ~= 0 then
      return cb(failure(res))
    end
    local f = vim.split(res.stdout, FS, { plain = true })
    cb(nil, { author = f[1] or "", date = f[2] or "", description = f[3] or "" })
  end)
end

return M
