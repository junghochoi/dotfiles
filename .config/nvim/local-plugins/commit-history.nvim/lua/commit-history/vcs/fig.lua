local config = require("commit-history.config")
local job = require("commit-history.job")

local FS, RS, LS, KS = "\31", "\30", "\29", "\28"

local LOG_TEMPLATE = table.concat({
  "{node}",
  "{p1node}",
  "{phase}",
  "{rev}",
  "{clid}",
  "{clnumber}",
  [[{ifcontains(rev, revset("."), "1", "")}]],
  "{p4base}",
  "{date|hgdate}",
  "{mailed}",
  "{lgtm}",
  "{unresolvedcomments}",
  "{piper_change_number}",
  "{obsolete}",
  [[{join(instabilities, ",")}]],
  "{desc|firstline}",
  [[{ifeq(phase, "public", "", "{join(file_adds, "\x1d")}\x1f{join(file_mods, "\x1d")}\x1f{join(file_dels, "\x1d")}\x1f{file_copies % "{name}\x1c{source}\x1d"}")}]],
}, [[\x1f]]) .. [[\x1e]]

local STATUS_TEMPLATE = table.concat({
  "{itemtype}",
  "{status}",
  "{path}",
  "{source}",
  "{unresolved}",
  "{unfinished}",
  "{unfinishedmsg}",
}, [[\x1f]]) .. [[\x1e]]

local DESCRIBE_TEMPLATE = [[{author}\x1f{date|isodate}\x1f{desc}]]

local STATUS_MAP = { M = "M", A = "A", R = "D", ["!"] = "D", ["?"] = "?" }
local NULL_ID = string.rep("0", 40)
local CHUNK = 200

local Fig = {}
Fig.__index = Fig

local M = {}

function M.find_root(dir)
  return vim.fs.root(dir, ".hg")
end

function M.new(root)
  local cmd = config.options.fig.cmd
  if not cmd then
    cmd = vim.fn.executable("chg") == 1 and "chg" or "hg"
  end
  return setmetatable({ name = "fig", root = root, cmd = cmd }, Fig)
end

local function failure(res)
  local msg = vim.trim(res.stderr or "")
  if msg == "" then
    msg = "hg exited with code " .. tostring(res.code)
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

local function parse_changes(adds, mods, dels, copies)
  local sources = {}
  for _, item in ipairs(split(copies, LS)) do
    local name, source = item:match("^(.-)" .. KS .. "(.*)$")
    if name and source ~= "" then
      sources[name] = source
    end
  end
  local changes = {}
  for _, p in ipairs(split(adds, LS)) do
    changes[#changes + 1] = { path = p, status = "A", source = sources[p] }
  end
  for _, p in ipairs(split(mods, LS)) do
    changes[#changes + 1] = { path = p, status = "M" }
  end
  for _, p in ipairs(split(dels, LS)) do
    changes[#changes + 1] = { path = p, status = "D" }
  end
  table.sort(changes, by_path)
  return changes
end

function M.parse_log(out)
  local commits, publics = {}, {}
  for rec in vim.gsplit(out, RS, { plain = true, trimempty = true }) do
    local f = vim.split(rec, FS, { plain = true })
    if #f >= 16 then
      local entry = {
        id = f[1],
        parent = f[2] ~= NULL_ID and f[2] ~= "" and f[2] or nil,
        phase = f[3],
        rev = tonumber(f[4]),
        change_id = f[5] ~= "" and f[5] or nil,
        cl = f[6] ~= "" and ("cl/" .. f[6]) or nil,
        current = f[7] == "1",
        is_p4base = f[8] ~= "",
        time = tonumber((f[9] or ""):match("^%-?%d+")),
        badges = {
          mailed = f[10] ~= "",
          lgtm = f[11] ~= "",
          comments = tonumber(f[12]),
        },
        piper = f[13] ~= "" and f[13] or nil,
        obsolete = f[14] ~= "",
        orphan = (f[15] or ""):find("orphan", 1, true) ~= nil,
        title = f[16],
      }
      if entry.phase == "public" then
        publics[#publics + 1] = entry
      else
        entry.changes = parse_changes(f[17], f[18], f[19], f[20])
        commits[#commits + 1] = entry
      end
    end
  end
  return commits, publics
end

function M.parse_mergestate(out)
  local ok, decoded = pcall(vim.json.decode, out or "")
  if not ok or type(decoded) ~= "table" or type(decoded[1]) ~= "table" then
    return nil
  end
  local item = decoded[1]
  local ms = { files = {} }
  for _, c in ipairs(item.commits or {}) do
    if c.node and c.node ~= "" and c.node ~= NULL_ID then
      local info = { rev = c.node, label = (c.label and c.label ~= "") and c.label or nil }
      if c.name == "local" then
        ms.ours = info
      elseif c.name == "other" then
        ms.theirs = info
      end
    end
  end
  for _, f in ipairs(item.files or {}) do
    if f.path and f.path ~= "" then
      local base_rev
      if f.ancestor_node and f.ancestor_node ~= "" and f.ancestor_node ~= NULL_ID then
        for _, ex in ipairs(f.extras or {}) do
          if ex.key == "ancestorlinknode" and ex.value and ex.value ~= "" and ex.value ~= NULL_ID then
            base_rev = ex.value
            break
          end
        end
      end
      ms.files[f.path] = {
        state = f.state,
        ours_path = (f.local_path and f.local_path ~= "") and f.local_path or f.path,
        theirs_path = (f.other_path and f.other_path ~= "") and f.other_path or f.path,
        base_path = (f.ancestor_path and f.ancestor_path ~= "") and f.ancestor_path or f.path,
        base_rev = base_rev,
        ours_absent = f.local_key == "" or f.local_key == NULL_ID,
        theirs_absent = f.other_node == "" or f.other_node == NULL_ID,
      }
    end
  end
  return ms
end

---@return CommitHistory.Change[] changes
---@return CommitHistory.WdirState state
function M.parse_status(out)
  local state = { unresolved = {}, unresolved_count = 0 }
  local entries, seen = {}, {}
  local continue_cmd
  for rec in vim.gsplit(out, RS, { plain = true, trimempty = true }) do
    local f = vim.split(rec, FS, { plain = true })
    if vim.trim(f[1] or "") == "morestatus" then
      state.unfinished = (f[6] or "") ~= "" and f[6] or nil
      continue_cmd = (f[7] or ""):match("To continue:%s*([^\n]+)")
    else
      local path = f[3] or ""
      local unresolved = (f[5] or "") ~= ""
      if path ~= "" then
        if unresolved and not state.unresolved[path] then
          state.unresolved[path] = true
          state.unresolved_count = state.unresolved_count + 1
        end
        local status = STATUS_MAP[vim.trim(f[2] or "")] or (unresolved and "M" or nil)
        if status and not seen[path] then
          seen[path] = true
          local source = (f[4] or "") ~= "" and f[4] or nil
          entries[#entries + 1] = { path = path, status = status, source = status == "A" and source or nil }
        end
      end
    end
  end
  local changes = {}
  for _, e in ipairs(entries) do
    local original = e.status == "?" and e.path:match("^(.*)%.orig$")
    local backup = original and (state.unresolved[original] or (state.unfinished and seen[original]))
    if not backup then
      changes[#changes + 1] = e
    end
  end
  table.sort(changes, by_path)
  if state.unfinished or state.unresolved_count > 0 then
    state.label = (state.unfinished or "merge") .. " in progress"
    continue_cmd = continue_cmd and vim.trim(continue_cmd)
    if state.unresolved_count > 0 then
      state.hint = "hg resolve --mark, then " .. (continue_cmd or ("finish the " .. (state.unfinished or "merge")))
    else
      state.hint = continue_cmd
    end
  end
  return changes, state
end

local function pick_base(commits, publics)
  for _, p in ipairs(publics) do
    if p.is_p4base then
      return p
    end
  end
  for _, p in ipairs(publics) do
    if p.current then
      return p
    end
  end
  if publics[1] then
    return publics[1]
  end
  local ids = {}
  for _, c in ipairs(commits) do
    ids[c.id] = true
  end
  for _, c in ipairs(commits) do
    if c.parent and not ids[c.parent] then
      return { id = c.parent, title = "" }
    end
  end
end

function Fig:_run(args, priority, cb)
  local cmd = { self.cmd }
  vim.list_extend(cmd, args)
  job.run(cmd, { cwd = self.root, priority = priority }, cb)
end

local function stack_revset(mode)
  if mode == "ancestors" then
    return "draft() & ::."
  end
  local stack = "draft() & (::. + .::)"
  return string.format("(%s) + (draft() & (predecessors(%s) - (%s))::)", stack, stack, stack)
end

function Fig:load(opts, cb)
  local revset = string.format("%s + (%s) + .", stack_revset(opts.stack), config.options.fig.base_revset)
  self:_run({ "log", "-r", revset, "-T", LOG_TEMPLATE }, 100, function(res)
    if res.code ~= 0 then
      return cb(failure(res))
    end
    local ok, commits, publics = pcall(M.parse_log, res.stdout)
    if not ok then
      return cb("couldn't parse hg log output: " .. tostring(commits))
    end
    local base_entry = pick_base(commits, publics)
    if not base_entry then
      return cb("couldn't determine the base revision of the stack")
    end
    local current
    for _, c in ipairs(commits) do
      if c.current then
        current = c.id
      end
    end
    if not current then
      for _, p in ipairs(publics) do
        if p.current then
          current = p.id
        end
      end
    end
    cb(nil, {
      commits = commits,
      current = current or base_entry.id,
      base = {
        id = base_entry.id,
        title = base_entry.title,
        label = base_entry.piper and ("Piper " .. base_entry.piper) or ("base " .. base_entry.id:sub(1, 12)),
      },
    })
  end)
end

function Fig:status(cb)
  local args = { "status", "-C", "--config", "commands.status.verbose=true", "-T", STATUS_TEMPLATE }
  self:_run(args, 100, function(res)
    if res.code ~= 0 then
      return cb(failure(res))
    end
    local ok, changes, state = pcall(M.parse_status, res.stdout)
    if not ok then
      return cb("couldn't parse hg status output: " .. tostring(changes))
    end
    if not (state.unfinished or state.unresolved_count > 0) then
      return cb(nil, changes, state)
    end
    self:_run({ "debugmergestate", "-Tjson" }, 100, function(mres)
      if mres.code == 0 then
        state.mergestate = M.parse_mergestate(mres.stdout)
      end
      cb(nil, changes, state)
    end)
  end)
end

function Fig:resolve(path, mark, cb)
  local flag = mark and "--mark" or "--unmark"
  self:_run({ "resolve", flag, "--", "path:" .. path }, 100, function(res)
    if res.code == 0 then
      cb(nil)
    else
      cb(failure(res))
    end
  end)
end

function Fig:fetch(rev, paths, dest, priority, cb)
  local chunks = {}
  for i = 1, #paths, CHUNK do
    chunks[#chunks + 1] = vim.list_slice(paths, i, math.min(i + CHUNK - 1, #paths))
  end
  if #chunks == 0 then
    return cb(nil)
  end
  local pending, first_err = #chunks, nil
  local pattern = dest:gsub("%%", "%%%%") .. "/%p"
  for _, chunk in ipairs(chunks) do
    local args = { "cat", "-r", rev, "-o", pattern, "--" }
    for _, p in ipairs(chunk) do
      args[#args + 1] = "path:" .. p
    end
    self:_run(args, priority, function(res)
      if res.code ~= 0 and res.code ~= 1 then
        first_err = first_err or failure(res)
      end
      pending = pending - 1
      if pending == 0 then
        cb(first_err)
      end
    end)
  end
end

function Fig:describe(rev, cb)
  self:_run({ "log", "-r", rev, "-T", DESCRIBE_TEMPLATE }, 100, function(res)
    if res.code ~= 0 then
      return cb(failure(res))
    end
    local f = vim.split(res.stdout, FS, { plain = true })
    cb(nil, { author = f[1] or "", date = f[2] or "", description = f[3] or "" })
  end)
end

return M
