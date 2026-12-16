local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(root)
vim.o.columns = 200
vim.o.lines = 50

local function sh(args, cwd)
  local res = vim.system(args, { cwd = cwd, text = true }):wait()
  if res.code ~= 0 then
    error(table.concat(args, " ") .. " failed: " .. (res.stderr or ""))
  end
  return res.stdout
end

local function write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local f = assert(io.open(path, "wb"))
  f:write(text)
  f:close()
end

local repo = vim.fn.tempname()
vim.fn.mkdir(repo, "p")
local function hg(...)
  return sh(vim.list_extend({ "hg", "-q", "--config", "ui.username=test" }, { ... }), repo)
end
local P = repo .. "/google3/pkg/"

hg("init")
write(P .. "keep.go", "a\nb\nc\nd\ne\n")
write(P .. "mv_src.go", "x\ny\n")
write(P .. "del.go", "del\n")
write(P .. "sub/miss.go", "miss\n")
write(P .. "sub/rm.go", "rm\n")
write(P .. "blob.bin", "\0\1binary")
hg("add", ".")
hg("commit", "-m", "Piper base CL")
hg("phase", "-p", "-r", ".")
write(P .. "keep.go", "a\nB\nc\nd\ne\n")
write(P .. "new.go", "new 1\n")
hg("add", P .. "new.go")
hg("commit", "-m", "Commit one: modify keep, add new")
hg("mv", P .. "mv_src.go", P .. "mv_dst.go")
hg("rm", P .. "del.go")
write(P .. "blob.bin", "\0\2binary changed")
hg("commit", "-m", "Commit two: rename mv_src, delete del")
write(P .. "new.go", "new 1\nnew 3\n")
hg("commit", "-m", "Commit three: extend new")
hg("update", "-r", "2")
write(P .. "keep.go", "a\nB\nc\nD\ne\n")
write(P .. "added.go", "added\n")
hg("add", P .. "added.go")
os.remove(P .. "sub/miss.go")
hg("rm", P .. "sub/rm.go")
write(P .. "untracked.go", "untracked\n")
hg("cp", P .. "keep.go", P .. "keep_copy.go")

local failures = 0
local function check(cond, msg)
  if cond then
    print("ok    " .. msg)
  else
    failures = failures + 1
    print("FAIL  " .. msg)
  end
end

local notifications = {}
vim.notify = function(msg, level)
  notifications[#notifications + 1] = { msg = msg, level = level }
end

vim.cmd.cd(repo)
local cache = vim.fn.tempname()
require("commit-history").setup({ cache = { dir = cache, max_age_days = 0 } })
local started = vim.uv.hrtime()
local view = require("commit-history").open()
assert(view, "view didn't open: " .. vim.inspect(notifications))

local function wait_shown(what)
  local ok = vim.wait(30000, function()
    return view.model ~= nil and view.diff.shown_key ~= nil
  end, 20)
  check(ok, "loaded " .. what)
end

wait_shown("initial view")
print(string.format("      first diff after %.0f ms", (vim.uv.hrtime() - started) / 1e6))

local function panel_lines()
  return vim.api.nvim_buf_get_lines(view.panel.buf, 0, -1, false)
end
print(table.concat(panel_lines(), "\n"))

local ids = {}
for id, node in pairs(view.model.nodes) do
  if node.kind == "commit" then
    ids[node.commit.title:match("^Commit (%w+)")] = id
  end
end

local text = table.concat(panel_lines(), "\n")
check(text:find("Local changes", 1, true) ~= nil, "panel lists local changes")
check(text:find("├─╯", 1, true) ~= nil, "local changes fork off the checked-out commit")
check(text:find("Piper", 1, true) == nil and text:find("base ", 1, true) ~= nil, "base row rendered")
check(view.selection.chain[1] == "wdir", "local changes selected by default")
check(#view.selection.files == 6, "six local file changes")
check(vim.wo[view.after_win].winbar:find("Working copy (editable)", 1, true) ~= nil, "after winbar names the working copy")
check(vim.wo[view.before_win].winbar:find("parent: Commit two", 1, true) ~= nil, "before winbar names the parent commit")

local keep_index
for i, f in ipairs(view.selection.files) do
  if f.path:match("keep%.go$") then
    keep_index = i
  end
end
view.diff.shown_key = nil
view:open_file(keep_index)
wait_shown("keep.go diff")
local before = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(view.before_win), 0, -1, false)
local after = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(view.after_win), 0, -1, false)
check(vim.deep_equal(before, { "a", "B", "c", "d", "e" }), "before side is keep.go from commit one")
check(vim.deep_equal(after, { "a", "B", "c", "D", "e" }), "after side is the working copy")
check(vim.wo[view.before_win].diff and vim.wo[view.after_win].diff, "both panes in diff mode")
check(vim.bo[vim.api.nvim_win_get_buf(view.after_win)].buftype == "", "working copy pane is the real file buffer")

local split_number = vim.wo[view.after_win].number
vim.api.nvim_win_set_cursor(view.after_win, { 4, 0 })
vim.api.nvim_set_current_win(view.after_win)
view:toggle_unified()
local uwin = view.diff.unified_win
check(view.diff.layout == "unified" and #view.diff.wins == 1 and uwin == view.after_win, "toggle switches to one unified pane")
local ubuf = vim.api.nvim_win_get_buf(uwin)
check(
  vim.deep_equal(vim.api.nvim_buf_get_lines(ubuf, 0, -1, false), { "a", "B", "c", "d", "D", "e" }),
  "unified pane interleaves removed and added lines"
)
check(not vim.wo[uwin].diff and vim.wo[uwin].statuscolumn:find("unified", 1, true) ~= nil, "unified pane uses its own gutter")
check(vim.api.nvim_win_get_cursor(uwin)[1] == 5, "unified keeps the cursor on the same working copy line")
check(vim.wo[uwin].winbar:find("Working copy (editable)", 1, true) ~= nil, "unified winbar names the after side")
vim.api.nvim_win_set_cursor(uwin, { 1, 0 })
vim.api.nvim_feedkeys("]c", "x", false)
check(vim.api.nvim_win_get_cursor(uwin)[1] == 4, "]c jumps to the next unified hunk")
view.diff.shown_key = nil
view:open_file(keep_index)
wait_shown("keep.go unified reopen")
check(view.diff.layout == "unified", "unified view sticks across files")
view:toggle_unified()
check(
  view.diff.layout == "diff2"
    and #view.diff.wins == 2
    and vim.wo[view.before_win].diff
    and vim.wo[view.after_win].diff
    and vim.wo[view.after_win].number == split_number
    and vim.wo[view.after_win].statuscolumn == "",
  "toggle restores the side-by-side diff and window options"
)
check(
  vim.api.nvim_win_get_cursor(view.before_win)[1] == 4 and vim.api.nvim_get_current_win() == view.before_win,
  "a removed line maps back to the BEFORE pane"
)

view.diff.shown_key = nil
view:select({ ids.one, ids.two })
wait_shown("combined range")
local listed = {}
for _, f in ipairs(view.selection.files) do
  listed[#listed + 1] = f.status .. " " .. f.path:gsub("^google3/pkg/", "")
end
check(
  vim.deep_equal(listed, { "M blob.bin", "D del.go", "M keep.go", "R mv_dst.go", "A new.go" }),
  "combined range files: " .. table.concat(listed, ", ")
)
check(vim.wo[view.after_win].winbar:find("+ 1 earlier commit", 1, true) ~= nil, "range label")
check(vim.wo[view.before_win].winbar:find("base ", 1, true) ~= nil, "range compares against the base")

view.diff.shown_key = nil
view:open_file(1)
vim.wait(10000, function()
  return view.diff.shown_key ~= nil
end, 20)
local msg = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(view.before_win), 0, -1, false)
check(table.concat(msg, ""):find("Binary file", 1, true) ~= nil, "binary file shows a placeholder")

notifications = {}
local prev_chain = view.selection.chain
view:select({ ids.three, "wdir" })
check(#notifications == 1 and view.selection.chain == prev_chain, "branching selection rejected")

local row_of = function(id)
  for lnum, row in pairs(view.panel.rows) do
    if row.type == "node" and row.id == id then
      return lnum
    end
  end
end
vim.api.nvim_set_current_win(view.panel_win)
vim.api.nvim_win_set_cursor(view.panel_win, { row_of(ids.three), 0 })
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<CR>", true, false, true), "x", false)
check(view.selection.chain[1] == ids.three and #view.selection.chain == 1, "<CR> on a commit selects it")

vim.api.nvim_win_set_cursor(view.panel_win, { row_of(ids.two), 0 })
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("Vj<CR>", true, false, true), "x", false)
check(
  #view.selection.chain == 2 and view.selection.chain[1] == ids.two and view.selection.chain[2] == ids.one,
  "visual <CR> combines adjacent commits"
)

vim.api.nvim_win_set_cursor(view.panel_win, { row_of(ids.three), 0 })
local down = row_of(ids.one) - row_of(ids.three)
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("V" .. down .. "j<CR>", true, false, true), "x", false)
check(
  #view.selection.chain == 3
    and view.selection.chain[1] == ids.three
    and view.selection.chain[3] == ids.one
    and not view.selection.set.wdir,
  "checked out mid-stack: V from the commit above @ down to its ancestor skips Local changes"
)

notifications = {}
local kept = view.selection.chain
vim.api.nvim_win_set_cursor(view.panel_win, { row_of(ids.three), 0 })
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("Vj<CR>", true, false, true), "x", false)
check(#notifications == 1 and view.selection.chain == kept, "V ending on a side branch is rejected")

vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Tab>", true, false, true), "x", false)
check(view.active == 2, "<Tab> moves to the next file")

local function floats()
  local n = 0
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_get_config(w).relative ~= "" then
      n = n + 1
    end
  end
  return n
end
vim.api.nvim_set_current_win(view.panel_win)
view:help()
check(floats() == 1, "help opens a float")
vim.cmd("fclose!")
vim.api.nvim_set_current_win(view.panel_win)
vim.api.nvim_win_set_cursor(view.panel_win, { row_of(ids.two), 0 })
view:show_info(ids.two)
vim.wait(10000, function()
  return floats() == 1
end, 20)
check(floats() == 1, "commit details open a float")
vim.cmd("fclose!")

local file_row
for lnum, row in pairs(view.panel.rows) do
  if row.type == "file" and view.selection.files[row.index].path:match("keep%.go$") then
    file_row = lnum
  end
end
vim.api.nvim_set_current_win(view.panel_win)
vim.api.nvim_win_set_cursor(view.panel_win, { file_row, 0 })
vim.api.nvim_feedkeys("gf", "x", false)
check(
  vim.api.nvim_get_current_tabpage() ~= view.tab and vim.api.nvim_buf_get_name(0):match("keep%.go$") ~= nil,
  "gf opens the working copy file in another tab"
)
vim.api.nvim_set_current_tabpage(view.tab)

view:select({ "wdir" })
wait_shown("local changes again")
for i, f in ipairs(view.selection.files) do
  if f.path:match("keep%.go$") then
    keep_index = i
  end
end
view:open_file(keep_index)
wait_shown("keep.go working copy")
local key = view.diff.shown_key
local wbuf = vim.api.nvim_win_get_buf(view.after_win)
vim.api.nvim_buf_set_lines(wbuf, 0, 1, false, { "A" })
vim.api.nvim_buf_call(wbuf, function()
  vim.cmd("silent write")
end)
write(P .. "later.go", "later\n")
vim.wait(5000, function()
  return #view.model.nodes.wdir.changes == 7
end, 20)
check(#view.model.nodes.wdir.changes == 7, "saving refreshes local changes")
check(view.diff.shown_key == key and vim.api.nvim_win_get_buf(view.after_win) == wbuf, "save keeps the current diff in place")

local function pane_lines(win)
  return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
end
local function wait_reload()
  vim.wait(10000, function()
    return not view.loading and not view.reload_queued
  end, 20)
end
local function file_index(pattern)
  for i, f in ipairs(view.selection.files) do
    if f.path:match(pattern) then
      return i
    end
  end
end

vim.api.nvim_buf_set_lines(wbuf, 0, -1, false, { "a", "B", "c", "d", "e" })
vim.api.nvim_buf_call(wbuf, function()
  vim.cmd("silent write")
end)
vim.wait(5000, function()
  return #view.model.nodes.wdir.changes == 6
end, 20)
check(
  #view.model.nodes.wdir.changes == 6 and view.diff.shown_key == key and vim.api.nvim_win_get_buf(view.after_win) == wbuf,
  "reverting the shown file and saving keeps its diff in place"
)

write(P .. "keep.go", "a\nB\nc\nd\ne\nexternal\n")
check(require("commit-history").open() == view, ":CommitHistoryView refreshes the open view")
wait_reload()
check(view.active ~= nil and view.active == file_index("keep%.go$"), "refresh stays on the kept file once it changes again")
check(
  vim.deep_equal(pane_lines(view.after_win), { "a", "B", "c", "d", "e", "external" }),
  "refresh re-reads the working copy pane from disk"
)
check(
  vim.api.nvim_win_call(view.after_win, function()
    return vim.fn.diff_hlID(6, 1)
  end) ~= 0,
  "refresh re-diffs the reread working copy"
)

write(P .. "keep.go", "a\nB\nc\nd\ne\nexternal\nagain\n")
local other = vim.fn.bufadd(P .. "saved.go")
vim.fn.bufload(other)
vim.api.nvim_buf_set_lines(other, 0, -1, false, { "saved" })
vim.api.nvim_buf_call(other, function()
  vim.cmd("silent write")
end)
vim.wait(5000, function()
  return #pane_lines(view.after_win) == 7
end, 20)
check(pane_lines(view.after_win)[7] == "again", "saving another file also rereads the working copy pane")

hg("commit", "-A", "-m", "Commit four: absorb local changes")
require("commit-history").open()
wait_reload()
text = table.concat(panel_lines(), "\n")
check(text:find("Commit four", 1, true) ~= nil and text:find("clean", 1, true) ~= nil, "refresh picks up a commit made outside Neovim")
check(
  view.diff.shown_key == nil and table.concat(pane_lines(view.before_win), ""):find("No local changes", 1, true) ~= nil,
  "refresh drops the diff of local changes that were committed"
)

vim.cmd.cd(vim.fs.dirname(repo))
vim.api.nvim_set_current_win(view.panel_win)
write(P .. "fresh.go", "fresh\n")
local seen = #notifications
check(require("commit-history").open() == view, ":CommitHistoryView in the view's tab refreshes it from any working directory")
wait_reload()
check(
  #notifications == seen and table.concat(panel_lines(), "\n"):find("fresh.go", 1, true) ~= nil,
  "refresh from outside the repo lists the new file"
)
vim.cmd.cd(repo)

local fig = require("commit-history.vcs.fig")
local parse_status = fig.parse_status
fig.parse_status = function()
  error("unexpected output")
end
view:reload()
wait_reload()
fig.parse_status = parse_status
check(
  (view.error or ""):find("couldn't parse hg status output", 1, true) ~= nil,
  "a bad hg status shows an error instead of wedging the view"
)
view:reload()
wait_reload()
check(view.error == nil and not view.loading, "the next refresh recovers")

local reopened_at = vim.uv.hrtime()
view:close()
local leftover = 0
for _, b in ipairs(vim.api.nvim_list_bufs()) do
  if vim.api.nvim_buf_get_name(b):match("^commithistory://") then
    leftover = leftover + 1
  end
end
check(leftover == 0, "closing wipes scratch buffers")
check(#vim.api.nvim_list_tabpages() == 1, "closing removes the tab")
vim.cmd("tabnew")
vim.cmd("edit " .. vim.fn.fnameescape(P .. "keep.go"))
check(
  vim.wo.winbar:find("CommitHistory", 1, true) == nil,
  "a working copy file opened after closing the view doesn't inherit its winbar"
)
vim.cmd("tabclose")

view = require("commit-history").open()
wait_shown("reopened view")
print(string.format("      reopen with warm cache: %.0f ms", (vim.uv.hrtime() - reopened_at) / 1e6))
view:close()

local repo2 = vim.fn.tempname()
vim.fn.mkdir(repo2 .. "/google3/pkg", "p")
local function hg2(...)
  local args = vim.list_extend({ "hg", "-q", "-y", "--config", "ui.username=test", "--config", "ui.merge=internal:merge" }, { ... })
  return vim.system(args, { cwd = repo2, text = true }):wait()
end
local Q = repo2 .. "/google3/pkg/"
hg2("init")
write(Q .. "f.go", "1\n2\n3\n4\n5\n")
write(Q .. "g.go", "g\n")
hg2("add", ".")
hg2("commit", "-m", "base")
hg2("phase", "-p", "-r", ".")
write(Q .. "g.go", "g A\n")
hg2("commit", "-m", "A: edit g")
write(Q .. "f.go", "1 B\n2\n3\n4\n5\n")
hg2("commit", "-m", "B: edit f line 1")
write(Q .. "f.go", "1 B\n2\n3 C\n4\n5\n")
hg2("commit", "-m", "C: edit f line 3")
hg2("update", "-r", "2")
write(Q .. "f.go", "1 B\n2\n3 LOCAL\n4\n5\n")
hg2("amend")
local evolve = hg2("evolve", "--any")
check(evolve.code ~= 0, "evolve stops on the conflict")

vim.cmd.cd(repo2)
vim.cmd("enew")
view = require("commit-history").open()
wait_shown("mid-evolve view")
local lines = panel_lines()
print(table.concat(lines, "\n"))
text = table.concat(lines, "\n")
check(text:find("evolve in progress · 1 unresolved file", 1, true) ~= nil, "banner names the interrupted evolve")
check(text:find("hg resolve --mark, then hg evolve --continue", 1, true) ~= nil, "banner says how to finish")
check(text:find("1 unresolved · 1 file", 1, true) ~= nil, "Local changes row counts the conflict")
check(text:find("Conflicts · Local changes (1)", 1, true) ~= nil, "Conflicts section rendered")
check(text:find("U f.go 1", 1, true) ~= nil, "conflicted file marked U with live conflict count")
check(text:find(".orig", 1, true) == nil, ".orig backup hidden")
check(text:find("orphan", 1, true) ~= nil and text:find("obsolete", 1, true) ~= nil, "orphan and its obsolete parent stay visible")
check(vim.wo[view.after_win].winbar:find("unresolved conflict", 1, true) ~= nil, "LOCAL bar flags the conflict")
check(
  view.diff.layout == "diff3_horizontal" and #view.diff.wins == 3,
  "conflicted file opens in 3-way horizontal merge layout"
)
check(
  vim.deep_equal(pane_lines(view.diff.ours_win), { "1 B", "2", "3 LOCAL", "4", "5" }),
  "OURS pane shows destination commit content"
)
check(
  vim.deep_equal(pane_lines(view.diff.theirs_win), { "1 B", "2", "3 C", "4", "5" }),
  "THEIRS pane shows evolving commit content"
)
check(
  vim.wo[view.diff.ours_win].diff and vim.wo[view.diff.local_win].diff and vim.wo[view.diff.theirs_win].diff,
  "all three merge panes are in diff mode"
)
check(vim.api.nvim_win_get_cursor(view.diff.local_win)[1] == 3, "cursor jumps to the first conflict marker")

vim.api.nvim_set_current_win(view.diff.local_win)
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("g<C-x>", true, false, true), "x", false)
check(view.diff.layout == "diff3_mixed" and #view.diff.wins == 3, "g<C-x> switches to diff3_mixed")
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("g<C-x>", true, false, true), "x", false)
check(
  view.diff.layout == "diff4_mixed"
    and #view.diff.wins == 4
    and vim.deep_equal(pane_lines(view.diff.base_win), { "1 B", "2", "3", "4", "5" }),
  "g<C-x> switches to diff4_mixed and populates BASE"
)
vim.api.nvim_feedkeys("1do", "x", false)
check(vim.deep_equal(pane_lines(view.diff.local_win), { "1 B", "2", "3", "4", "5" }), "1do obtains hunk from BASE in 4-way layout")
vim.api.nvim_buf_call(vim.api.nvim_win_get_buf(view.diff.local_win), function()
  vim.cmd("silent undo")
end)
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("g<C-x>", true, false, true), "x", false)
check(
  view.diff.layout == "diff1_plain" and #view.diff.wins == 1 and not vim.wo[view.diff.local_win].diff,
  "g<C-x> switches to diff1_plain without diff mode"
)
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("g<C-x>", true, false, true), "x", false)
check(view.diff.layout == "diff3_horizontal", "g<C-x> cycles back to diff3_horizontal")

vim.api.nvim_win_set_cursor(view.diff.local_win, { 1, 0 })
vim.api.nvim_feedkeys("]x", "x", false)
check(vim.api.nvim_win_get_cursor(view.diff.local_win)[1] == 3, "]x jumps to the conflict marker")

vim.api.nvim_feedkeys("\\cb", "x", false)
check(vim.deep_equal(pane_lines(view.diff.local_win), { "1 B", "2", "3", "4", "5" }), "<leader>cb infers BASE on a 2-way hg conflict")
vim.api.nvim_buf_call(vim.api.nvim_win_get_buf(view.diff.local_win), function()
  vim.cmd("silent undo")
end)
vim.api.nvim_win_set_cursor(view.diff.local_win, { 3, 0 })
vim.api.nvim_feedkeys("2do", "x", false)
check(vim.deep_equal(pane_lines(view.diff.local_win), { "1 B", "2", "3 LOCAL", "4", "5" }), "2do obtains hunk from OURS")
vim.api.nvim_buf_call(vim.api.nvim_win_get_buf(view.diff.local_win), function()
  vim.cmd("silent undo")
end)
vim.api.nvim_win_set_cursor(view.diff.local_win, { 3, 0 })
vim.api.nvim_feedkeys("\\ct", "x", false)
check(vim.deep_equal(pane_lines(view.diff.local_win), { "1 B", "2", "3 C", "4", "5" }), "<leader>ct chooses THEIRS")
check(table.concat(panel_lines(), "\n"):find("U f.go ✓", 1, true) ~= nil, "sidebar shows ✓ once conflict markers are cleared")

local orphan
for id, node in pairs(view.model.nodes) do
  if node.kind == "commit" and node.commit.orphan then
    orphan = id
  end
end
view.diff.shown_key = nil
view:select({ orphan })
wait_shown("orphan commit diff")
check(view.diff.layout == "diff2" and #view.diff.wins == 2, "selecting a non-conflicted commit restores 2-way layout")
before = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(view.before_win), 0, -1, false)
after = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(view.after_win), 0, -1, false)
check(
  vim.deep_equal(before, { "1 B", "2", "3", "4", "5" }) and vim.deep_equal(after, { "1 B", "2", "3 C", "4", "5" }),
  "orphan diffs against its original parent"
)
check(vim.wo[view.after_win].winbar:find("[orphan]", 1, true) ~= nil, "AFTER bar labels the orphan")

view.diff.shown_key = nil
view:select({ "wdir" })
wait_shown("back to conflicted local changes")
vim.api.nvim_set_current_win(view.diff.local_win)
vim.api.nvim_feedkeys("-", "x", false)
vim.wait(10000, function()
  return view.model.state.unresolved_count == 0
end, 20)
text = table.concat(panel_lines(), "\n")
check(text:find("conflicts resolved", 1, true) ~= nil and text:find("   hg evolve --continue", 1, true) ~= nil, "'-' saves and marks the file resolved")
check(text:find("M f.go ✓", 1, true) ~= nil and view.diff.layout == "diff2", "resolved file moves to Files in 2-way diff")
local resolved_buf = vim.api.nvim_win_get_buf(view.after_win)
local has_ca = false
for _, m in ipairs(vim.api.nvim_buf_get_keymap(resolved_buf, "n")) do
  if m.lhs == "\\ca" then
    has_ca = true
  end
end
check(not has_ca, "merge-only keymaps are removed from the working copy buffer once resolved")

vim.api.nvim_feedkeys("-", "x", false)
vim.wait(10000, function()
  return view.model.state.unresolved_count == 1 and view.diff.layout == "diff3_horizontal"
end, 20)
check(view.model.state.unresolved_count == 1, "'-' on a resolved merge file unmarks it back to Conflicts")

vim.api.nvim_feedkeys("-", "x", false)
vim.wait(10000, function()
  return view.model.state.unresolved_count == 0
end, 20)

hg2("evolve", "--continue")
view.last_reload = nil
view:reload()
vim.wait(10000, function()
  return not view.loading and view.model.state.label == nil
end, 20)
text = table.concat(panel_lines(), "\n")
check(text:find("in progress", 1, true) == nil, "banner gone once evolve finishes")
check(text:find("orphan", 1, true) == nil and text:find("obsolete", 1, true) == nil, "stack is linear again")
view:close()
vim.fn.delete(repo2, "rf")

local errors = {}
for _, n in ipairs(notifications) do
  if n.level == vim.log.levels.ERROR then
    errors[#errors + 1] = n.msg
  end
end
check(#errors == 0, "no error notifications " .. vim.inspect(errors))

vim.fn.delete(repo, "rf")
vim.fn.delete(cache, "rf")
print(failures == 0 and "\nall e2e checks passed" or string.format("\n%d e2e checks failed", failures))
os.exit(failures == 0 and 0 or 1)
