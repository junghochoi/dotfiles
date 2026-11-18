local M = {}

function M.notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "CommitHistory" })
end

function M.width(s)
  return vim.api.nvim_strwidth(s)
end

function M.truncate(s, max)
  if max <= 0 then
    return ""
  end
  if M.width(s) <= max then
    return s
  end
  if max == 1 then
    return "…"
  end
  local out = vim.fn.strcharpart(s, 0, max - 1)
  while M.width(out) > max - 1 do
    out = vim.fn.strcharpart(out, 0, vim.fn.strchars(out) - 1)
  end
  return out .. "…"
end

function M.truncate_left(s, max)
  if max <= 0 then
    return ""
  end
  if M.width(s) <= max then
    return s
  end
  if max == 1 then
    return "…"
  end
  local out = vim.fn.strcharpart(s, vim.fn.strchars(s) - (max - 1))
  while M.width(out) > max - 1 do
    out = vim.fn.strcharpart(out, 1)
  end
  return "…" .. out
end

---@return string dir, string name
function M.split_path(path)
  local dir, name = path:match("^(.*)/([^/]*)$")
  if not dir then
    return "", path
  end
  return dir, name
end

function M.common_dir(paths)
  local common
  for _, p in ipairs(paths) do
    local dir = M.split_path(p)
    if common == nil then
      common = dir
    else
      while common ~= "" and dir ~= common and dir:sub(1, #common + 1) ~= common .. "/" do
        common = common:match("^(.*)/[^/]*$") or ""
      end
    end
    if common == "" then
      break
    end
  end
  return common or ""
end

function M.escape_statusline(s)
  return (s:gsub("%%", "%%%%"))
end

function M.plural(n, word)
  return string.format("%d %s%s", n, word, n == 1 and "" or "s")
end

return M
