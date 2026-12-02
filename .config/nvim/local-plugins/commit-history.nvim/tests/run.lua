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
local conflict = require("commit-history.conflict")
local fig = require("commit-history.vcs.fig")
local jj = require("commit-history.vcs.jj")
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

test("range: from the top row down to the bottom row, skipping side branches", function()
  local m = stack()
  eq(m:range("c3", "c1"), { "c3", "c2", "c1" })
  eq(m:range(WDIR, "c1"), { WDIR, "c2", "c1" })
  eq(m:range("c4", "c2"), { "c4", "c2" })
  eq(m:range("c2", "c2"), { "c2" })
  eq((m:range("c3", WDIR)), nil)
  eq((m:range("c4", "c3")), nil)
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
    "Mailed", "", "2", "", "", "orphan", "Add handler",
    P .. "new.go" .. LS .. P .. "dst.go", P .. "keep.go", P .. "src.go", P .. "dst.go" .. KS .. P .. "src.go" .. LS,
  }, FS)
  local public = table.concat({
    string.rep("b", 40), string.rep("c", 40), "public", "5", "", "", "", "p4base", "1789000000 0",
    "", "", "", "1023841825", "", "", "Someone else's CL",
  }, FS)
  local commits, publics = fig.parse_log(draft .. RS .. public .. RS)
  eq(#commits, 1)
  eq(#publics, 1)
  local c = commits[1]
  eq(c.parent, string.rep("b", 40))
  eq(c.cl, "cl/1023036826")
  eq(c.current, true)
  eq(c.change_id, "33")
  eq(c.obsolete, false)
  eq(c.orphan, true)
  eq(c.title, "Add handler")
  eq(c.badges, { mailed = true, lgtm = false, comments = 2 })
  eq(paths(c.changes), { "A dst.go <- src.go", "M keep.go", "A new.go", "D src.go" })
  eq(publics[1].piper, "1023841825")
  eq(publics[1].is_p4base, true)
end)

local function status_out(items)
  local FS, RS = "\31", "\30"
  local recs = {}
  for _, it in ipairs(items) do
    recs[#recs + 1] = table.concat(it, FS)
  end
  return table.concat(recs, RS) .. RS
end

test("fig: parse_status maps hg codes", function()
  local changes, state = fig.parse_status(status_out({
    { "file", "M", P .. "keep.go", "", "", "", "" },
    { "file", "A", P .. "copy.go", P .. "keep.go", "", "", "" },
    { "file", "R", P .. "rm.go", "", "", "", "" },
    { "file", "!", P .. "miss.go", "", "", "", "" },
    { "file", "?", P .. "new.go", "", "", "", "" },
    { "file", "?", P .. "notes.orig", "", "", "", "" },
  }))
  eq(paths(changes), { "A copy.go <- keep.go", "M keep.go", "D miss.go", "? new.go", "? notes.orig", "D rm.go" })
  eq(state, { unresolved = {}, unresolved_count = 0 })
end)

test("fig: parse_status reports an interrupted evolve with conflicts", function()
  local changes, state = fig.parse_status(status_out({
    { "file", "M", P .. "f.go", "", "True", "", "" },
    { "file", "M", P .. "g.go", "", "", "", "" },
    { "file", "?", P .. "f.go.orig", "", "", "", "" },
    { "file", "?", P .. "g.go.orig", "", "", "", "" },
    { "file", "", P .. "h.go", "", "True", "", "" },
    {
      "morestatus", "", "", "", "", "evolve",
      "To continue:    hg evolve --continue\nTo abort:       hg evolve --abort\n",
    },
  }))
  eq(paths(changes), { "M f.go", "M g.go", "M h.go" })
  eq(state.unresolved, { [P .. "f.go"] = true, [P .. "h.go"] = true })
  eq(state.unresolved_count, 2)
  eq(state.label, "evolve in progress")
  eq(state.hint, "hg resolve --mark, then hg evolve --continue")
  local _, resolved = fig.parse_status(status_out({
    { "file", "M", P .. "f.go", "", "", "", "" },
    { "morestatus", "", "", "", "", "evolve", "To continue:    hg evolve --continue\n" },
  }))
  eq(resolved.unresolved_count, 0)
  eq(resolved.hint, "hg evolve --continue")
end)

test("graph: an amended commit keeps its orphaned child visible", function()
  local m = Model.new({
    commits = {
      commit("a", "base", 1, { ch("g.go", "M") }),
      commit("b_old", "a", 2, { ch("f.go", "M") }, { obsolete = true }),
      commit("c", "b_old", 3, { ch("f.go", "M") }, { orphan = true }),
      commit("b_new", "a", 4, { ch("f.go", "M") }, { current = true }),
    },
    base = { id = "base", label = "Piper 1" },
    current = "b_new",
  }, { ch("f.go", "M") }, { unresolved = { [P .. "f.go"] = true }, unresolved_count = 1 })
  eq(render(m), {
    "W  wdir",
    "o  b_new",
    "│ o  c",
    "│ o  b_old",
    "├─╯",
    "o  a",
    "B  base",
  })
  eq(m:range("c", "a"), { "c", "b_old", "a" })
  local files = m:files(m:spec({ WDIR }))
  eq(files[1].conflict, true)
  eq(m:files(m:spec({ "c" }))[1].conflict, nil)
end)

test("jj: parse_log splits the stack from the immutable base", function()
  local FS, RS, LS, KS = "\31", "\30", "\29", "\28"
  local function rec(fields)
    return table.concat(fields, FS)
  end
  local function change(status, source, path)
    return status .. KS .. P .. source .. KS .. P .. path
  end
  local wc = rec({ "w", "s", "wwwwwwww", "ww", "1", "", "", "1795192436", "", "", "", "", "0", "", "" })
  local stacked = rec({
    "s", "b", "ssssssss", "ss", "", "", "1", "1795192000", "Add handler",
    "cl/1023036826" .. KS .. "1" .. LS .. "feature" .. KS .. "", "1", "", "2", "",
    table.concat({
      change("modified", "keep.go", "keep.go"),
      change("renamed", "src.go", "dst.go"),
      change("copied", "keep.go", "keep_copy.go"),
      change("added", "new.go", "new.go"),
      change("removed", "gone.go", "gone.go"),
    }, LS),
  })
  local base = rec({ "b", "p1" .. LS .. "p2", "bbbbbbbb", "bb", "", "1", "", "1789000000", "Someone else's CL", "", "", "", "0", "1023841825", "" })
  local commits, immutables = jj.parse_log(wc .. RS .. stacked .. RS .. base .. RS)
  eq(#commits, 2)
  eq(#immutables, 1)
  local w, s = commits[1], commits[2]
  eq(w.current, true)
  eq(w.title, "(no description set)")
  eq(w.parent, "s")
  eq(w.cl, nil)
  eq(w.changes, {})
  eq(w.rev > s.rev, true, "jj's newest-first order ranks the working copy above its parent")
  eq(s.cl, "cl/1023036826")
  eq(s.conflict, true)
  eq(s.short_change_id, "ss")
  eq(s.badges, { mailed = true, lgtm = false, comments = 2, upload = true })
  eq(paths(s.changes), { "A dst.go <- src.go", "D gone.go", "M keep.go", "A keep_copy.go <- keep.go", "A new.go", "D src.go" })
  eq(immutables[1].parent, "p1")
  eq(immutables[1].piper, "1023841825")
end)

local function jj_stack()
  return Model.new({
    commits = {
      commit("c1", "base", 1, { ch("keep.go", "M"), ch("new.go", "A") }),
      commit("c2", "c1", 2, { ch("new.go", "M"), ch("gone.go", "D") }, { current = true }),
      commit("c3", "c2", 3, { ch("keep.go", "M"), ch("new.go", "M") }),
    },
    base = { id = "base", label = "Piper 123" },
    current = "c2",
    working_copy = "c2",
  }, {})
end

test("jj: the working-copy commit is a normal row with no Local changes", function()
  local m = jj_stack()
  eq(m.nodes[WDIR], nil)
  eq(render(m), { "o  c3", "@  c2", "o  c1", "B  base" })
  eq((m:chain({ WDIR })), nil)
  eq(m:range("c3", "c1"), { "c3", "c2", "c1" })
end)

test("jj: diffs ending at the working-copy commit show the real file", function()
  local m = jj_stack()
  local spec = m:spec({ "c2" })
  local files = m:files(spec)
  eq(paths(files), { "D gone.go", "M new.go" })
  eq(m:sides(spec, files[1]).after, { kind = "absent" })
  local sides = m:sides(spec, files[2])
  eq(sides.before, { kind = "blob", rev = "c1", path = P .. "new.go" })
  eq(sides.after, { kind = "wdir", path = P .. "new.go" })
  local range = m:spec(m:chain({ "c1", "c2" }))
  local keep = m:files(range)[2]
  eq(keep.path, P .. "keep.go")
  eq(m:sides(range, keep).after, { kind = "wdir", path = P .. "keep.go" })
end)

test("jj: a child of the working-copy commit diffs against its stored content", function()
  local m = jj_stack()
  local spec = m:spec({ "c3" })
  local sides = m:sides(spec, m:files(spec)[2])
  eq(sides.before, { kind = "blob", rev = "c2", path = P .. "new.go" })
  eq(sides.after, { kind = "blob", rev = "c3", path = P .. "new.go" })
end)

test("jj: prefetch skips the working-copy commit, which is read from disk", function()
  local plan = {}
  for _, item in ipairs(jj_stack():prefetch_plan()) do
    plan[item.rev] = #item.paths
  end
  eq(plan, { c1 = 2, c3 = 2, base = 2 })
end)

test("vcs: the nearest repository root wins", function()
  local vcs = require("commit-history.vcs")
  local outer = vim.fn.tempname()
  vim.fn.mkdir(outer .. "/.hg", "p")
  vim.fn.mkdir(outer .. "/inner/.jj", "p")
  vim.fn.mkdir(outer .. "/inner/pkg", "p")
  eq(vcs.detect(outer .. "/inner/pkg").name, "jj")
  eq(vcs.detect(outer).name, "fig")
  vim.fn.delete(outer, "rf")
end)

test("util: truncation and common directory", function()
  eq(util.truncate("abcdef", 4), "abc…")
  eq(util.truncate("abc", 4), "abc")
  eq(util.truncate_left("google3/a/b/c", 6), "…a/b/c")
  eq(util.common_dir({ "google3/a/b/x.go", "google3/a/c/y.go" }), "google3/a")
  eq(util.common_dir({ "google3/a/x.go", "google3/a/b/y.go" }), "google3/a")
  eq(util.common_dir({ "x.go", "google3/a/y.go" }), "")
end)

test("conflict: parses 2-way hg, 3-way diff3, and infers base for 2-way markers", function()
  local lines = {
    "edited header",
    "1",
    "<<<<<<< destination: a9dd0e16 - B",
    "2 ours",
    "=======",
    "2 theirs",
    ">>>>>>> evolving: e6db9b6f - C",
    "middle",
    "<<<<<<< ours",
    "4 ours",
    "||||||| base",
    "4 base",
    "=======",
    "4 theirs",
    ">>>>>>> theirs",
    "5",
  }
  local cs, cur, idx = conflict.parse(lines, 5)
  eq(#cs, 2)
  eq(idx, 1)
  eq(cur.first, 3)
  eq(cur.last, 7)
  eq(cur.has_base, false)
  eq(cur.ours, { "2 ours" })
  eq(cur.theirs, { "2 theirs" })
  eq(cs[2].has_base, true)
  eq(cs[2].base, { "4 base" })

  local base_full = { "orig header", "1", "2 base", "2 base extra", "middle", "4 base", "5" }
  eq(conflict.choose_lines(cs[1], "ours", base_full, cs, lines), { "2 ours" })
  eq(conflict.choose_lines(cs[1], "theirs", base_full, cs, lines), { "2 theirs" })
  eq(conflict.choose_lines(cs[1], "all", base_full, cs, lines), { "2 ours", "2 theirs" })
  eq(conflict.choose_lines(cs[1], "none", base_full, cs, lines), {})
  eq(conflict.choose_lines(cs[1], "base", base_full, cs, lines), { "2 base", "2 base extra" })
  eq(conflict.choose_lines(cs[2], "base", base_full, cs, lines), { "4 base" })

  eq(conflict.next_index(cs, 1, 1), 1)
  eq(conflict.next_index(cs, 1, -1), 2)
  eq(conflict.next_index(cs, 5, 1), 2)
  eq(conflict.next_index(cs, 5, -1), 2)
  eq(conflict.next_index(cs, 8, 1), 2)
  eq(conflict.next_index(cs, 8, -1), 1)
  eq(conflict.next_index(cs, 16, 1), 1)
  eq(conflict.next_index(cs, 16, -1), 2)
end)

test("conflict: parses jj diff and snapshot markers in either section order", function()
  local jj_diff = {
    "a",
    "<<<<<<< conflict 1 of 2",
    '%%%%%%% diff from: zvlzsqkr 3411d674 "base"',
    '\\\\\\\\\\\\\\        to: rnvrzvvo fe48912a "side1"',
    "-b",
    "+B1",
    '+++++++ rquostry 1b50eade "side2"',
    "B2",
    "B2_extra",
    ">>>>>>> conflict 1 of 2 ends",
    "c",
    "<<<<<<< conflict 2 of 2",
    '+++++++ rnvrzvvo fe48912a "side1"',
    "F1",
    '%%%%%%% diff from: zvlzsqkr 3411d674 "base"',
    '\\\\\\\\\\\\\\        to: rquostry 1b50eade "side2"',
    "-f",
    ">>>>>>> conflict 2 of 2 ends",
    "g",
  }
  local cs = conflict.parse(jj_diff)
  eq(#cs, 2)
  eq(cs[1].ours, { "B1" })
  eq(cs[1].base, { "b" })
  eq(cs[1].theirs, { "B2", "B2_extra" })
  eq(cs[1].ours_label, 'rnvrzvvo fe48912a "side1"')
  eq(cs[1].theirs_label, 'rquostry 1b50eade "side2"')
  eq(cs[2].ours, { "F1" })
  eq(cs[2].base, { "f" })
  eq(cs[2].theirs, {})

  local snap = table.concat({
    "head",
    "<<<<<<<<<<< conflict 1 of 1",
    "+++++++++++ side_one",
    "<<<<<<< literal marker inside file",
    "----------- anc",
    "orig",
    "+++++++++++ side_two",
    "changed",
    ">>>>>>>>>>> conflict 1 of 1 ends",
    "tail",
    "",
  }, "\n")
  local split = conflict.split_snapshot(snap)
  eq(split.ours, { "head", "<<<<<<< literal marker inside file", "tail" })
  eq(split.base, { "head", "orig", "tail" })
  eq(split.theirs, { "head", "changed", "tail" })
  eq(split.ours_label, "side_one")
  eq(split.base_label, "anc")
  eq(split.theirs_label, "side_two")
end)

test("fig: parse_mergestate extracts commits, renames, absent sides, and resolved state", function()
  local Z = string.rep("0", 40)
  local L, O, B = string.rep("1", 40), string.rep("2", 40), string.rep("3", 40)
  local json = vim.json.encode({
    {
      commits = {
        { name = "local", label = "destination", node = L },
        { name = "other", label = "evolving", node = O },
      },
      files = {
        {
          path = "f.go",
          state = "u",
          local_path = "f_old.go",
          other_path = "f.go",
          ancestor_path = "f_anc.go",
          ancestor_node = string.rep("9", 40),
          local_key = "default/f.go/abc",
          other_node = string.rep("8", 40),
          extras = { { key = "ancestorlinknode", value = B } },
        },
        {
          path = "both_added.go",
          state = "r",
          local_path = "both_added.go",
          other_path = "both_added.go",
          ancestor_path = "both_added.go",
          ancestor_node = Z,
          local_key = Z,
          other_node = string.rep("7", 40),
          extras = { { key = "ancestorlinknode", value = Z } },
        },
      },
    },
  })
  local ms = fig.parse_mergestate(json)
  eq(ms.ours, { rev = L, label = "destination" })
  eq(ms.theirs, { rev = O, label = "evolving" })
  eq(ms.files["f.go"], {
    state = "u",
    ours_path = "f_old.go",
    theirs_path = "f.go",
    base_path = "f_anc.go",
    base_rev = B,
    ours_absent = false,
    theirs_absent = false,
  })
  eq(ms.files["both_added.go"].base_rev, nil)
  eq(ms.files["both_added.go"].ours_absent, true)
  eq(ms.files["both_added.go"].state, "r")
end)

test("model: orders conflicts first and surfaces jj conflicted files on empty commits", function()
  local m = Model.new({
    commits = {
      commit("c1", "base", 1, { ch("z.go", "M") }, { conflict = true, conflicts = { P .. "c_merge.go" } }),
      commit("c2", "c1", 2, {}, { current = true, conflict = true, conflicts = { P .. "c_merge.go" } }),
    },
    base = { id = "base", label = "Piper 1" },
    current = "c2",
    working_copy = "c2",
  }, {})
  local wc_files = m:files(m:spec({ "c2" }))
  eq(#wc_files, 1)
  eq(wc_files[1], { path = P .. "c_merge.go", status = "M", conflict = true })
  local c1_files = m:files(m:spec({ "c1" }))
  eq(#c1_files, 2)
  eq(c1_files[1].path, P .. "c_merge.go")
  eq(c1_files[1].conflict, true)
  eq(c1_files[2].path, P .. "z.go")
  eq(c1_files[2].conflict, nil)
  local msides = m:merge_sides(m:spec({ "c2" }), wc_files[1])
  eq(msides.mode, "snapshot")
  eq(msides.local_side, { kind = "wdir", path = P .. "c_merge.go" })
  eq(msides.snapshot, { kind = "blob", rev = "c2-conflict", path = P .. "c_merge.go" })
end)

test("unified: interleaves removed and added lines with old/new line numbers", function()
  local unified = require("commit-history.unified")
  local u = unified.build({ "a", "b", "c", "d" }, { "a", "B", "c", "d", "e" }, 6)
  eq(u.lines, { "a", "b", "B", "c", "d", "e" })
  eq(u.kind, { " ", "-", "+", " ", " ", "+" })
  eq(u.old, { 1, 2, nil, 3, 4, nil })
  eq(u.new, { 1, nil, 2, 3, 4, 5 })
  eq(u.hunks, { 2, 6 })
  eq(u.folds, {})
end)

test("unified: highlights only the changed span of paired lines", function()
  local unified = require("commit-history.unified")
  local u = unified.build({ "local x = 1" }, { "local x = 42" }, 6)
  eq(u.inline[1], { 10, 11 })
  eq(u.inline[2], { 10, 12 })
  u = unified.build({ "x = é" }, { "x = è" }, 6)
  eq(u.inline[1], { 4, 6 })
  eq(u.inline[2], { 4, 6 })
end)

test("unified: folds unchanged runs beyond the context", function()
  local unified = require("commit-history.unified")
  local a = {}
  for i = 1, 20 do
    a[i] = tostring(i)
  end
  local b = vim.deepcopy(a)
  b[10] = "ten"
  local u = unified.build(a, b, 2)
  eq(u.hunks, { 10 })
  eq(u.folds, { { 1, 7 }, { 14, 21 } })
  eq(unified.build(a, a, 2).folds, {})
end)

print(string.format("\n%d/%d passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
