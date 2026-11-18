local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(root)

local failures, total = 0, 0

local function test(name, fn)
  total = total + 1
  local ok, err = pcall(fn)
  if ok then
    print("ok    " .. name)
  else
    failures = failures + 1
    print("FAIL  " .. name .. "\n      " .. tostring(err):gsub("\n", "\n      "))
  end
end

local function eq(actual, expected, msg)
  if not vim.deep_equal(actual, expected) then
    error(string.format("%s\nexpected: %s\nactual:   %s", msg or "", vim.inspect(expected), vim.inspect(actual)), 2)
  end
end

local Model = require("commit-history.model")
local fig = require("commit-history.vcs.fig")
local util = require("commit-history.util")
local WDIR = Model.WDIR

local P = "google3/pkg/"

local function commit(id, parent, rev, changes, extra)
  return vim.tbl_extend("force", {
    id = id,
    parent = parent,
    rev = rev,
    title = "Commit " .. id,
    current = false,
    badges = { lgtm = false, mailed = false },
    changes = changes,
  }, extra or {})
end

local function ch(path, status, source)
  return { path = P .. path, status = status, source = source and (P .. source) or nil }
end

local function stack(opts)
  opts = opts or {}
  local commits = {
    commit("c1", "base", 1, { ch("keep.go", "M"), ch("new.go", "A") }),
    commit("c2", "c1", 2, { ch("del.go", "D"), ch("mv_dst.go", "A", "mv_src.go"), ch("mv_src.go", "D") }, { change_id = "42" }),
  }
  if not opts.linear then
    commits[#commits + 1] = commit("c3", "c2", 3, { ch("new.go", "M") })
    if not opts.no_branch then
      commits[#commits + 1] = commit("c4", "c2", 4, { ch("branch.go", "A") })
    end
  end
  local wdir = opts.clean and {}
    or {
      ch("added.go", "A"),
      ch("keep.go", "M"),
      ch("keep_copy.go", "A", "keep.go"),
      ch("sub/miss.go", "D"),
      ch("sub/rm.go", "D"),
      ch("untracked.go", "?"),
    }
  return Model.new({ commits = commits, base = { id = "base", label = "Piper 123" }, current = "c2" }, wdir)
end

local function glyph(node)
  if node.kind == "wdir" then
    return "W"
  elseif node.kind == "base" then
    return "B"
  elseif node.id == "c2" then
    return "@"
  end
  return "o"
end

local function render(model)
  local rows = model:graph(glyph)
  local out = {}
  for _, r in ipairs(rows) do
    local text = table.concat(r.cells):gsub("%s+$", "")
    out[#out + 1] = r.kind == "node" and (text .. "  " .. r.id) or text
  end
  return out
end

local function paths(entries)
  local out = {}
  for _, e in ipairs(entries) do
    out[#out + 1] = e.status .. " " .. e.path:sub(#P + 1) .. (e.source and (" <- " .. e.source:sub(#P + 1)) or "")
  end
  return out
end

test("graph: local changes sit on the tip of a linear stack", function()
  eq(render(stack({ linear = true })), { "W  wdir", "@  c2", "o  c1", "B  base" })
end)

test("graph: mid-stack checkout forks local changes off the current commit", function()
  eq(render(stack({ no_branch = true })), {
    "o  c3",
    "│ W  wdir",
    "├─╯",
    "@  c2",
    "o  c1",
    "B  base",
  })
end)

test("graph: sibling branches above the current commit", function()
  eq(render(stack()), {
    "o  c4",
    "│ o  c3",
    "│ │ W  wdir",
    "├─┴─╯",
    "@  c2",
    "o  c1",
    "B  base",
  })
end)

test("chain: valid selections", function()
  local m = stack()
  eq(m:chain({ WDIR }), { WDIR })
  eq(m:chain({ "c1", WDIR, "c2" }), { WDIR, "c2", "c1" })
  eq(m:chain({ "c4", "c2" }), { "c4", "c2" })
  eq(m:chain({ "c3", "base", "c2" }), { "c3", "c2" })
end)

test("chain: rejects selections that aren't one line of history", function()
  local m = stack()
  local function rejects(ids)
    local chain, err = m:chain(ids)
    eq(chain, nil, vim.inspect(ids))
    assert(type(err) == "string")
  end
  rejects({ "c3", WDIR })
  rejects({ "c3", WDIR, "c2" })
  rejects({ "c3", "c1" })
  rejects({ "base" })
  rejects({})
end)

test("files: single commit folds rename into one entry", function()
  local m = stack()
  eq(paths(m:files(m:spec({ "c2" }))), { "D del.go", "R mv_dst.go <- mv_src.go" })
end)

test("files: combined range reports net status", function()
  local m = stack()
  eq(paths(m:files(m:spec(m:chain({ "c1", "c2", "c3" })))), {
    "D del.go",
    "M keep.go",
    "R mv_dst.go <- mv_src.go",
    "A new.go",
  })
end)

test("files: local changes", function()
  local m = stack()
  eq(paths(m:files(m:spec({ WDIR }))), {
    "A added.go",
    "M keep.go",
    "C keep_copy.go <- keep.go",
    "D sub/miss.go",
    "D sub/rm.go",
    "? untracked.go",
  })
end)

test("files: local changes plus commits", function()
  local m = stack()
  eq(paths(m:files(m:spec(m:chain({ WDIR, "c2", "c1" })))), {
    "A added.go",
    "D del.go",
    "M keep.go",
    "C keep_copy.go <- keep.go",
    "R mv_dst.go <- mv_src.go",
    "A new.go",
    "D sub/miss.go",
    "D sub/rm.go",
    "? untracked.go",
  })
end)

test("files: added then deleted inside the range disappears", function()
  local m = Model.new({
    commits = {
      commit("a", "base", 1, { ch("tmp.go", "A") }),
      commit("b", "a", 2, { ch("tmp.go", "D") }),
    },
    base = { id = "base", label = "Piper 1" },
    current = "b",
  }, {})
  eq(paths(m:files(m:spec(m:chain({ "a", "b" })))), {})
end)

test("resolve: content comes from the last commit that touched the path", function()
  local m = stack()
  eq(m:resolve("c3", P .. "new.go"), { kind = "blob", rev = "c3", path = P .. "new.go" })
  eq(m:resolve("c2", P .. "new.go"), { kind = "blob", rev = "c1", path = P .. "new.go" })
  eq(m:resolve("c2", P .. "sub/rm.go"), { kind = "blob", rev = "base", path = P .. "sub/rm.go" })
  eq(m:resolve("c2", P .. "del.go"), { kind = "absent" })
  eq(m:resolve(WDIR, P .. "sub/rm.go"), { kind = "absent" })
  eq(m:resolve(WDIR, P .. "keep.go"), { kind = "wdir", path = P .. "keep.go" })
  eq(m:resolve("unknown", P .. "x.go"), { kind = "blob", rev = "unknown", path = P .. "x.go" })
end)

test("sides: renamed file diffs against its source", function()
  local m = stack()
  local spec = m:spec({ "c2" })
  local entry = m:files(spec)[2]
  local sides = m:sides(spec, entry)
  eq(sides.before, { kind = "blob", rev = "base", path = P .. "mv_src.go" })
  eq(sides.after, { kind = "blob", rev = "c2", path = P .. "mv_dst.go" })
end)

test("prefetch: one batch per commit plus the base", function()
  local m = stack()
  local plan = {}
  for _, item in ipairs(m:prefetch_plan()) do
    local ps = {}
    for _, p in ipairs(item.paths) do
      ps[#ps + 1] = p:sub(#P + 1)
    end
    table.sort(ps)
    plan[item.rev] = ps
  end
  eq(plan, {
    c1 = { "keep.go", "new.go" },
    c2 = { "mv_dst.go" },
    c3 = { "new.go" },
    c4 = { "branch.go" },
    base = { "del.go", "keep.go", "mv_src.go", "sub/miss.go", "sub/rm.go" },
  })
end)

test("fig: parse_log splits drafts from the public base", function()
  local FS, RS, LS, KS = "\31", "\30", "\29", "\28"
  local draft = table.concat({
    string.rep("a", 40), string.rep("b", 40), "draft", "7", "33", "1023036826", "1", "", "1789651644 0",
    "Mailed", "", "2", "", "Add handler",
    P .. "new.go" .. LS .. P .. "dst.go", P .. "keep.go", P .. "src.go", P .. "dst.go" .. KS .. P .. "src.go" .. LS,
  }, FS)
  local public = table.concat({
    string.rep("b", 40), string.rep("c", 40), "public", "5", "", "", "", "p4base", "1789000000 0",
    "", "", "", "1023841825", "Someone else's CL",
  }, FS)
  local commits, publics = fig.parse_log(draft .. RS .. public .. RS)
  eq(#commits, 1)
  eq(#publics, 1)
  local c = commits[1]
  eq(c.parent, string.rep("b", 40))
  eq(c.cl, "cl/1023036826")
  eq(c.current, true)
  eq(c.change_id, "33")
  eq(c.badges, { mailed = true, lgtm = false, comments = 2 })
  eq(paths(c.changes), { "A dst.go <- src.go", "M keep.go", "A new.go", "D src.go" })
  eq(publics[1].piper, "1023841825")
  eq(publics[1].is_p4base, true)
end)

test("fig: parse_status maps hg codes", function()
  local FS, RS = "\31", "\30"
  local out = table.concat({
    "M" .. FS .. P .. "keep.go" .. FS,
    "A" .. FS .. P .. "copy.go" .. FS .. P .. "keep.go",
    "R" .. FS .. P .. "rm.go" .. FS,
    "!" .. FS .. P .. "miss.go" .. FS,
    "?" .. FS .. P .. "new.go" .. FS,
  }, RS) .. RS
  eq(paths(fig.parse_status(out)), { "A copy.go <- keep.go", "M keep.go", "D miss.go", "? new.go", "D rm.go" })
end)

test("util: truncation and common directory", function()
  eq(util.truncate("abcdef", 4), "abc…")
  eq(util.truncate("abc", 4), "abc")
  eq(util.truncate_left("google3/a/b/c", 6), "…a/b/c")
  eq(util.common_dir({ "google3/a/b/x.go", "google3/a/c/y.go" }), "google3/a")
  eq(util.common_dir({ "google3/a/x.go", "google3/a/b/y.go" }), "google3/a")
  eq(util.common_dir({ "x.go", "google3/a/y.go" }), "")
end)

print(string.format("\n%d/%d passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
