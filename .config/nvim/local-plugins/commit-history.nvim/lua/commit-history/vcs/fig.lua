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
  "{desc|firstline}",
  [[{ifeq(phase, "public", "", "{join(file_adds, "\x1d")}\x1f{join(file_mods, "\x1d")}\x1f{join(file_dels, "\x1d")}\x1f{file_copies % "{name}\x1c{source}\x1d"}")}]],
}, [[\x1f]]) .. [[\x1e]]

local STATUS_TEMPLATE = [[{status}\x1f{path}\x1f{source}\x1e]]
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
    if #f >= 14 then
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
        title = f[14],
      }
      if entry.phase == "public" then
        publics[#publics + 1] = entry
      else
        entry.changes = parse_changes(f[15], f[16], f[17], f[18])
        commits[#commits + 1] = entry
      end
    end
  end
  return commits, publics
end

function M.parse_status(out)
  local changes = {}
  for rec in vim.gsplit(out, RS, { plain = true, trimempty = true }) do
    local f = vim.split(rec, FS, { plain = true })
    local raw = vim.trim(f[1] or "")
    local status = STATUS_MAP[raw]
    if status and f[2] and f[2] ~= "" then
      local source = f[3] ~= "" and f[3] or nil
      changes[#changes + 1] = { path = f[2], status = status, source = status == "A" and source or nil }
    end
  end
  table.sort(changes, by_path)
  return changes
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

function Fig:load(opts, cb)
  local stack = opts.stack == "ancestors" and "draft() & ::." or "draft() & (::. + .::)"
  local revset = string.format("(%s) + (%s) + .", stack, config.options.fig.base_revset)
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
  self:_run({ "status", "-C", "-T", STATUS_TEMPLATE }, 100, function(res)
    if res.code ~= 0 then
      return cb(failure(res))
    end
    cb(nil, M.parse_status(res.stdout))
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
