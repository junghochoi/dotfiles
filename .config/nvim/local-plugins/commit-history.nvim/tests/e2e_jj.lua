local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(root)
vim.o.columns = 200
vim.o.lines = 50
vim.env.JJ_USER = "test"
vim.env.JJ_EMAIL = "test@example.com"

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
local function jj(...)
  return sh(vim.list_extend({ "jj", "--no-pager", "--color=never" }, { ... }), repo)
end
local P = repo .. "/google3/pkg/"

jj("git", "init")
write(P .. "keep.go", "a\nb\nc\nd\ne\n")
write(P .. "mv_src.go", "x\ny\n")
write(P .. "del.go", "del\n")
write(P .. "blob.bin", "\0\1binary")
jj("describe", "-m", "Piper base CL")
jj("bookmark", "create", "base", "-r", "@")
jj("new", "-m", "Commit one: modify keep, add new")
write(P .. "keep.go", "a\nB\nc\nd\ne\n")
write(P .. "new.go", "new 1\n")
jj("new", "-m", "Commit two: rename mv_src, delete del")
assert(os.rename(P .. "mv_src.go", P .. "mv_dst.go"))
os.remove(P .. "del.go")
write(P .. "blob.bin", "\0\2binary changed")
jj("new", "-m", "Commit three: extend new")
write(P .. "new.go", "new 1\nnew 3\n")
jj("config", "set", "--repo", 'revset-aliases."immutable_heads()"', "base")

local failures = 0
local function check(cond, msg)
  if cond then
    print("ok    " .. msg)
  else
    failures = failures + 1
    print("FAIL  " .. msg)
  end
end

local notifications, errors = {}, {}
vim.notify = function(msg, level)
  notifications[#notifications + 1] = { msg = msg, level = level }
  if level == vim.log.levels.ERROR then
    errors[#errors + 1] = msg
  end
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

local function wait_reload()
  vim.wait(10000, function()
    return not view.loading and not view.reload_queued
  end, 20)
end

local function panel_text()
  return table.concat(vim.api.nvim_buf_get_lines(view.panel.buf, 0, -1, false), "\n")
end

local function pane_lines(win)
  return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
end

local function winbar(win)
  return vim.wo[win].winbar
end

local function id_of(word)
  for id, node in pairs(view.model.nodes) do
    if node.kind == "commit" and node.commit.title:match("^Commit " .. word .. ":") then
      return id
    end
  end
end

local function listed()
  local out = {}
  for _, f in ipairs(view.selection.files) do
    out[#out + 1] = f.status .. " " .. f.path:gsub("^google3/pkg/", "")
  end
  return out
end

local function file_index(pattern)
  for i, f in ipairs(view.selection.files) do
    if f.path:match(pattern) then
      return i
    end
  end
end

local function floats()
  local wins = {}
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_get_config(w).relative ~= "" then
      wins[#wins + 1] = w
    end
  end
  return wins
end

wait_shown("initial view")
print(string.format("      first diff after %.0f ms", (vim.uv.hrtime() - started) / 1e6))
print(panel_text())

local text = panel_text()
check(view.model.nodes.wdir == nil and text:find("Local changes", 1, true) == nil, "no Local changes row")
check(text:find("@ Commit three", 1, true) ~= nil, "@ is drawn as a normal commit row")
check(text:find("base ", 1, true) ~= nil, "base row rendered")
check(view.model.current == id_of("three") and view.selection.chain[1] == id_of("three"), "a non-empty @ is selected by default")
check(winbar(view.after_win):find("Commit three: extend new (editable)", 1, true) ~= nil, "after winbar names @ and says it's editable")
check(winbar(view.before_win):find("parent: Commit two", 1, true) ~= nil, "before winbar names the parent commit")
local wbuf = vim.api.nvim_win_get_buf(view.after_win)
check(vim.bo[wbuf].buftype == "" and vim.api.nvim_buf_get_name(wbuf):match("new%.go$") ~= nil, "after pane is the real file")
check(vim.deep_equal(pane_lines(view.before_win), { "new 1" }), "before side is new.go from commit one")
check(vim.deep_equal(pane_lines(view.after_win), { "new 1", "new 3" }), "after side is the working copy")

local key = view.diff.shown_key
write(P .. "later.go", "later\n")
vim.api.nvim_buf_set_lines(wbuf, -1, -1, false, { "new 4" })
vim.api.nvim_buf_call(wbuf, function()
  vim.cmd("silent write")
end)
vim.wait(10000, function()
  local node = view.model.nodes[view.model.current]
  return node ~= nil and #node.changes == 2
end, 20)
wait_reload()
check(vim.deep_equal(listed(), { "A later.go", "M new.go" }), "saving rewrites @ and refreshes its files: " .. table.concat(listed(), ", "))
check(view.diff.shown_key == key and vim.api.nvim_win_get_buf(view.after_win) == wbuf, "save keeps the current diff in place")

view.diff.shown_key = nil
view:select({ id_of("two") })
wait_shown("commit two")
check(vim.deep_equal(listed(), { "M blob.bin", "D del.go", "R mv_dst.go" }), "jj renames fold into R: " .. table.concat(listed(), ", "))
check(winbar(view.after_win):find("(editable)", 1, true) == nil, "a commit below @ isn't editable")

view.diff.shown_key = nil
view:select_range(id_of("three"), id_of("one"))
wait_shown("range down from @")
check(
  #view.selection.chain == 3 and winbar(view.after_win):find("(editable) + 2 earlier commits", 1, true) ~= nil,
  "a range ending at @ diffs against the working copy"
)

wait_reload()
jj("new")
require("commit-history").open()
wait_reload()
text = panel_text()
check(text:find("(no description set)", 1, true) ~= nil and text:find("empty", 1, true) ~= nil, "jj new shows the empty @ as a normal row")
check(view.selection.chain[1] == id_of("three"), "refresh keeps the selection")

view:close()
view = require("commit-history").open()
wait_shown("reopened view")
check(view.selection.chain[1] == id_of("three") and #view.selection.chain == 1, "an empty @ defers the default selection to its parent")

wait_reload()
jj("edit", id_of("one"))
require("commit-history").open()
wait_reload()
check(view.model.current == id_of("one") and view.model.nodes[id_of("three")] ~= nil, "jj edit mid-stack keeps the commits above @")
check(not panel_text():find("(no description set)", 1, true), "the abandoned empty @ is gone")

view.diff.shown_key = nil
view:select({ id_of("three") })
wait_shown("child of @")
view.diff.shown_key = nil
view:open_file(file_index("new%.go$"))
wait_shown("new.go in the child of @")
check(
  vim.bo[vim.api.nvim_win_get_buf(view.before_win)].buftype ~= "" and vim.deep_equal(pane_lines(view.before_win), { "new 1" }),
  "a child of @ diffs against @'s stored content, not the editable file"
)
check(vim.deep_equal(pane_lines(view.after_win), { "new 1", "new 3", "new 4" }), "after side is the child's content")

write(P .. "new.go", "new 1\nnew X\n")
require("commit-history").open()
wait_reload()
vim.wait(10000, function()
  return view.diff.layout == "diff3_horizontal"
end, 20)
check(panel_text():find("conflict", 1, true) ~= nil, "editing @ under a child that now conflicts flags the child")
check(panel_text():find("Conflicts · Commit three", 1, true) ~= nil, "conflicted jj commit shows Conflicts section")
check(winbar(view.after_win):find("[conflict]", 1, true) ~= nil, "after winbar labels the conflicted commit")
check(
  vim.deep_equal(pane_lines(view.diff.ours_win), { "new 1", "new X" })
    and vim.deep_equal(pane_lines(view.diff.theirs_win), { "new 1", "new 3", "new 4" }),
  "read-only jj conflict opens in 3-way view with OURS and THEIRS"
)
local prev_notifs = #notifications
vim.api.nvim_set_current_win(view.diff.local_win)
vim.api.nvim_feedkeys("\\co", "x", false)
check(#notifications > prev_notifs, "resolving a read-only jj commit warns instead of mutating")

vim.api.nvim_set_current_win(view.panel_win)
view:show_info(id_of("one"))
vim.wait(10000, function()
  return #floats() == 1
end, 20)
local info = ""
for _, w in ipairs(floats()) do
  info = table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, -1, false), "\n")
end
check(info:find("Change", 1, true) ~= nil and info:find("working copy (@)", 1, true) ~= nil, "commit details show the change id and mark @")
vim.cmd("fclose!")

notifications = {}
local base_row
for lnum, row in pairs(view.panel.rows) do
  if row.type == "node" and view.model.nodes[row.id].kind == "base" then
    base_row = lnum
  end
end
vim.api.nvim_set_current_win(view.panel_win)
vim.api.nvim_win_set_cursor(view.panel_win, { base_row, 0 })
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<CR>", true, false, true), "x", false)
check(
  #notifications == 1 and notifications[1].msg:find("select a commit above it", 1, true) ~= nil,
  "the base row hint doesn't mention Local changes"
)

view:close()
jj("new", id_of("three"))
view = require("commit-history").open()
wait_shown("empty conflicted @ view")
vim.wait(10000, function()
  return view.diff.layout == "diff3_horizontal"
end, 20)
check(view.selection.chain[1] == view.model.wc, "an empty conflicted @ stays selected so conflicts are editable")
check(vim.bo[vim.api.nvim_win_get_buf(view.diff.local_win)].modifiable, "LOCAL pane on conflicted @ is editable")
vim.api.nvim_set_current_win(view.panel_win)
view.panel:focus_file(1)
vim.api.nvim_feedkeys("\\cT", "x", false)
check(
  vim.deep_equal(pane_lines(view.diff.local_win), { "new 1", "new 3", "new 4" }),
  "<leader>cT from the sidebar resolves the whole jj conflicted file to THEIRS"
)
check(panel_text():find("U new.go ✓", 1, true) ~= nil, "jj sidebar shows ✓ before saving")
local jj_wbuf = vim.api.nvim_win_get_buf(view.diff.local_win)
vim.api.nvim_buf_call(jj_wbuf, function()
  vim.cmd("silent write")
end)
vim.wait(10000, function()
  return view.diff.layout == "diff2" and not view.model.nodes[view.model.wc].commit.conflict
end, 20)
wait_reload()
check(
  view.diff.layout == "diff2" and not view.model.nodes[view.model.wc].commit.conflict,
  "saving resolved jj buffer snapshots @ and transitions back to 2-way diff"
)

view:close()
check(#errors == 0, "no error notifications " .. vim.inspect(errors))

vim.fn.delete(repo, "rf")
vim.fn.delete(cache, "rf")
print(failures == 0 and "\nall jj e2e checks passed" or string.format("\n%d jj e2e checks failed", failures))
os.exit(failures == 0 and 0 or 1)
