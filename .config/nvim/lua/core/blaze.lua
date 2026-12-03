-- Background `blaze build` for Go files in google3: compiler errors become
-- diagnostics (source "blaze") and a "BlazeBuild" quickfix list.
--   :BlazeBuild [target]  build the target owning the current file, or [target]
--   :BlazeBuildOnSave     toggle building on :w (vim.g.blaze_build_on_save)
-- --symlink_prefix=/ keeps blaze-bin & co. pointing at your own builds.
local M = {}

local ns = vim.api.nvim_create_namespace("blaze_build")
local qf_title = "BlazeBuild"
local state = {}

local function google3_root(path)
  return path:match("^(/google/[^/]+/cloud/[^/]+/[^/]+/google3)/")
end

local function refresh_statusline()
  pcall(function()
    require("lualine").refresh({ place = { "statusline" } })
  end)
end

local function resolve(root, file)
  file = file:gsub("^%./", ""):gsub("^google3/", "")
  if file:sub(1, 1) ~= "/" then
    file = root .. "/" .. file
  end
  return file
end

function M.parse(root, output)
  local items, notes, seen = {}, {}, {}
  for line in output:gmatch("[^\n]+") do
    local file, lnum, col, msg = line:match("^([^%s:]+%.go):(%d+):(%d+): (.+)$")
    if not file then
      file, lnum, msg = line:match("^([^%s:]+%.go):(%d+): (.+)$")
    end
    if not file then
      local f, l, c, m = line:match("^ERROR: ([^%s:]+):(%d+):(%d+): (.+)$")
      if f and not m:find("failed:? %(Exit") then
        file, lnum, col, msg = f, l, c, m
      end
    end
    if file then
      local item = { filename = resolve(root, file), lnum = tonumber(lnum), col = tonumber(col) or 1, text = msg, type = "E" }
      local key = table.concat({ item.filename, item.lnum, item.col, item.text }, "\0")
      if not seen[key] then
        seen[key] = true
        table.insert(items, item)
      end
    elseif line:match("^ERROR: ") or line:match("^FAILED: ") then
      table.insert(notes, { text = line, type = "E" })
    end
  end
  return items, notes
end

local function publish(st, items, notes, ok, open)
  for bufnr in pairs(st.bufs) do
    if vim.api.nvim_buf_is_valid(bufnr) then
      vim.diagnostic.reset(ns, bufnr)
    end
  end
  st.bufs = {}
  local by_buf = {}
  for _, item in ipairs(items) do
    local bufnr = vim.fn.bufadd(item.filename)
    by_buf[bufnr] = by_buf[bufnr] or {}
    table.insert(by_buf[bufnr], {
      lnum = item.lnum - 1,
      col = math.max(item.col - 1, 0),
      message = item.text,
      severity = vim.diagnostic.severity.ERROR,
      source = "blaze",
    })
  end
  for bufnr, diags in pairs(by_buf) do
    vim.diagnostic.set(ns, bufnr, diags)
    st.bufs[bufnr] = true
  end

  local qf_items = vim.list_extend(vim.deepcopy(items), #items == 0 and notes or {})
  local current_is_ours = vim.fn.getqflist({ title = 0 }).title == qf_title
  if current_is_ours or not ok then
    vim.fn.setqflist({}, current_is_ours and "r" or " ", { title = qf_title, items = qf_items })
  end
  if open and not ok and #qf_items > 0 then
    vim.cmd("botright copen | wincmd p")
  end
end

local function run(root, file, target, open)
  local st = state[root]
  if not st then
    st = { bufs = {} }
    state[root] = st
  end
  if st.job then
    st.pending = { file = file, target = target, open = open or (st.pending and st.pending.open) }
    return
  end

  local cmd = {
    "blaze", "build", "--keep_going", "--color=no", "--curses=no", "--noshow_progress", "--show_result=0",
    "--symlink_prefix=/",
  }
  if target then
    table.insert(cmd, target)
  else
    vim.list_extend(cmd, { "--compile_one_dependency", file:sub(#root + 2) })
  end

  st.status, st.started = "running", vim.uv.now()
  local ok, job = pcall(vim.system, cmd, { cwd = root, text = true }, vim.schedule_wrap(function(res)
    st.job = nil
    st.elapsed = (vim.uv.now() - st.started) / 1000
    local success = res.code == 0
    local items, notes = {}, {}
    if not success then
      items, notes = M.parse(root, (res.stdout or "") .. "\n" .. (res.stderr or ""))
    end
    st.status = success and "ok" or (#items > 0 and "errors" or "failed")
    st.count = #items
    publish(st, items, notes, success, open)
    refresh_statusline()
    local pending = st.pending
    if pending then
      st.pending = nil
      run(root, pending.file, pending.target, pending.open)
    end
  end))
  if not ok then
    st.status = nil
    vim.notify("BlazeBuild: " .. tostring(job), vim.log.levels.ERROR)
    return
  end
  st.job = job
  refresh_statusline()
end

function M.statusline()
  local root = google3_root(vim.api.nvim_buf_get_name(0))
  local st = root and state[root]
  if not st or not st.status then
    return ""
  end
  if st.status == "running" then
    return ("blaze %ds…"):format(math.floor((vim.uv.now() - st.started) / 1000))
  elseif st.status == "ok" then
    return ("blaze ✓ %ds"):format(math.floor(st.elapsed))
  elseif st.status == "errors" then
    return ("blaze ✗ %d"):format(st.count)
  end
  return "blaze ✗ :copen"
end

function M.color()
  local root = google3_root(vim.api.nvim_buf_get_name(0))
  local status = root and state[root] and state[root].status
  if status == "ok" then
    return "DiagnosticOk"
  elseif status == "running" then
    return "DiagnosticInfo"
  end
  return "DiagnosticError"
end

function M.setup()
  if vim.g.blaze_build_on_save == nil then
    vim.g.blaze_build_on_save = true
  end

  vim.api.nvim_create_user_command("BlazeBuild", function(opts)
    local file = vim.api.nvim_buf_get_name(0)
    local root = google3_root(file)
    if not root then
      vim.notify("BlazeBuild: not in a google3 workspace", vim.log.levels.WARN)
      return
    end
    run(root, file, opts.args ~= "" and opts.args or nil, true)
  end, { nargs = "?", desc = "blaze build the current file's target (or [target]) into diagnostics/quickfix" })

  vim.api.nvim_create_user_command("BlazeBuildOnSave", function()
    vim.g.blaze_build_on_save = not vim.g.blaze_build_on_save
    vim.notify("blaze build on save: " .. (vim.g.blaze_build_on_save and "on" or "off"))
  end, { desc = "Toggle blaze build on :w for google3 Go files" })

  local group = vim.api.nvim_create_augroup("blaze_build", { clear = true })
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = group,
    pattern = "*.go",
    callback = function(args)
      local file = vim.api.nvim_buf_get_name(args.buf)
      local root = google3_root(file)
      if vim.g.blaze_build_on_save and root then
        run(root, file)
      end
    end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      for _, st in pairs(state) do
        if st.job then
          st.job:kill("sigint")
        end
      end
    end,
  })
end

return M
