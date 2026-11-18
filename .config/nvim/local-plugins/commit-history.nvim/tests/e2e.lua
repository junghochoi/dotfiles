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

view = require("commit-history").open()
wait_shown("reopened view")
print(string.format("      reopen with warm cache: %.0f ms", (vim.uv.hrtime() - reopened_at) / 1e6))
view:close()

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
