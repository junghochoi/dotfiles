-- Per-file CiderLSP status from $/statusNotification (needs ciderlsp without
-- --noforward_sync_responses), shown in lualine.
local M = {}

local statuses = {}

local kind_names = { "ready", "indexing", "warning", "error", "building", "suspended" }
local ready_details = { ["Ready"] = true, ["Build ready"] = true }

local function normalize(path)
  if path:match("^file://") then
    path = vim.uri_to_fname(path)
  end
  local start = path:find("/google/", 1, true)
  return start and path:sub(start) or path
end

local function current()
  local name = vim.api.nvim_buf_get_name(0)
  return name ~= "" and statuses[normalize(name)] or nil
end

function M.handler(_, result)
  if type(result) ~= "table" or type(result.fileStatuses) ~= "table" then
    return
  end
  for path, status in pairs(result.fileStatuses) do
    statuses[normalize(path)] = type(status) == "table" and status or nil
  end
  vim.schedule(function()
    pcall(function()
      require("lualine").refresh({ place = { "statusline" } })
    end)
  end)
end

function M.statusline()
  local status = current()
  if not status then
    return ""
  end
  if status.kind == 1 then
    return "cider ✓"
  end
  local pick
  for _, id in ipairs({ "BUILD", "LSP" }) do
    for _, item in ipairs(status.statusItems or {}) do
      if not pick and item.id == id and item.detail and not ready_details[item.detail] then
        pick = item
      end
    end
  end
  local text = pick and pick.detail or kind_names[status.kind] or "unknown"
  text = text:gsub("%s*%(see %[.-%)%)", ""):gsub("%s+", " ")
  if vim.fn.strchars(text) > 48 then
    text = vim.fn.strcharpart(text, 0, 47) .. "…"
  end
  return "cider: " .. text
end

function M.color()
  local kind = (current() or {}).kind
  if kind == 1 then
    return "DiagnosticOk"
  elseif kind == 4 then
    return "DiagnosticError"
  elseif kind == 3 or kind == 6 then
    return "DiagnosticWarn"
  end
  return "DiagnosticInfo"
end

return M
