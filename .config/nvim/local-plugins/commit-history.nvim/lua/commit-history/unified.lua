local api = vim.api

local M = {}

local diff_fn = (vim.text and vim.text.diff) or vim.diff

local metas = {}

local function join(lines)
  if #lines == 0 then
    return ""
  end
  return table.concat(lines, "\n") .. "\n"
end

local function char_start(s, i)
  while i > 1 do
    local b = s:byte(i)
    if not b or b < 0x80 or b >= 0xC0 then
      break
    end
    i = i - 1
  end
  return i
end

local function char_end(s, i)
  while i < #s do
    local b = s:byte(i + 1)
    if b < 0x80 or b >= 0xC0 then
      break
    end
    i = i + 1
  end
  return i
end

local function changed_span(old, new)
  local lo, ln = #old, #new
  local p = 0
  while p < lo and p < ln and old:byte(p + 1) == new:byte(p + 1) do
    p = p + 1
  end
  local s = 0
  while s < lo - p and s < ln - p and old:byte(lo - s) == new:byte(ln - s) do
    s = s + 1
  end
  if p == 0 and s == 0 then
    return nil
  end
  p = char_start(old, p + 1) - 1
  return { p, char_end(old, lo - s) }, { p, char_end(new, ln - s) }
end

function M.context()
  return tonumber(vim.o.diffopt:match("context:(%d+)")) or 6
end

---@param a string[] before lines
---@param b string[] after lines
---@param ctx integer unchanged lines kept around each hunk; the rest folds
function M.build(a, b, ctx)
  local hunks = diff_fn(join(a), join(b), { result_type = "indices", algorithm = "histogram" }) or {}
  local out = { lines = {}, old = {}, new = {}, kind = {}, hunks = {}, folds = {}, inline = {} }
  local function push(kind, text, o, n)
    local row = #out.lines + 1
    out.lines[row] = text
    out.kind[row] = kind
    out.old[row] = o
    out.new[row] = n
    return row
  end
  local function equal_run(ai, bi, count, at_start, at_end)
    local first = #out.lines + 1
    for k = 0, count - 1 do
      push(" ", b[bi + k], ai + k, bi + k)
    end
    local last = #out.lines
    if #hunks == 0 then
      return
    end
    local fold_first = at_start and first or first + ctx
    local fold_last = at_end and last or last - ctx
    if fold_last - fold_first >= 1 then
      out.folds[#out.folds + 1] = { fold_first, fold_last }
    end
  end
  local ai, bi = 1, 1
  for i, h in ipairs(hunks) do
    local sa, ca, sb, cb = h[1], h[2], h[3], h[4]
    local a_first = ca == 0 and sa + 1 or sa
    equal_run(ai, bi, a_first - ai, i == 1, false)
    bi = bi + (a_first - ai)
    ai = a_first
    local del_rows, add_rows = {}, {}
    for k = 0, ca - 1 do
      del_rows[#del_rows + 1] = push("-", a[ai + k], ai + k, nil)
    end
    for k = 0, cb - 1 do
      add_rows[#add_rows + 1] = push("+", b[bi + k], nil, bi + k)
    end
    out.hunks[#out.hunks + 1] = del_rows[1] or add_rows[1]
    for k = 1, math.min(#del_rows, #add_rows) do
      local dr, ar = del_rows[k], add_rows[k]
      local ds, as = changed_span(out.lines[dr], out.lines[ar])
      if ds then
        out.inline[dr] = ds
        out.inline[ar] = as
      end
    end
    ai, bi = ai + ca, bi + cb
  end
  equal_run(ai, bi, #b - bi + 1, #hunks == 0, true)
  local width = #tostring(math.max(#a, #b, 1))
  out.width = width
  return out
end

function M.attach(buf, meta)
  metas[buf] = meta
end

function M.detach(buf)
  metas[buf] = nil
end

function M.meta(buf)
  return metas[buf]
end

local SIGN_HL = { ["-"] = "CommitHistoryUnifiedDeleteSign", ["+"] = "CommitHistoryUnifiedAddSign" }

function M.statuscolumn()
  local win = vim.g.statusline_winid
  local ok, buf = pcall(api.nvim_win_get_buf, win)
  local meta = ok and metas[buf]
  if not meta then
    return ""
  end
  local w = meta.width
  if vim.v.virtnum ~= 0 then
    return string.rep(" ", 2 * w + 4)
  end
  local row = vim.v.lnum
  local kind = meta.kind[row] or " "
  local fmt = "%%#CommitHistoryUnifiedLineNr#%" .. w .. "s %" .. w .. "s %%#%s#%s %%*"
  return string.format(fmt, meta.old[row] or "", meta.new[row] or "", SIGN_HL[kind] or "CommitHistoryUnifiedLineNr", kind)
end

return M
