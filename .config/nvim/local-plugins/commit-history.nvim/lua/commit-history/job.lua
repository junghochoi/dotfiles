local M = {}

M.max_jobs = 3

local queue = {}
local running = 0
local seq = 0

local function pump()
  while running < M.max_jobs and #queue > 0 do
    local job = table.remove(queue, 1)
    running = running + 1
    local ok, err = pcall(vim.system, job.cmd, { cwd = job.cwd, text = job.text }, function(res)
      vim.schedule(function()
        running = running - 1
        local cb_ok, cb_err = pcall(job.cb, res)
        if not cb_ok then
          vim.notify("CommitHistory: " .. tostring(cb_err), vim.log.levels.ERROR)
        end
        pump()
      end)
    end)
    if not ok then
      running = running - 1
      local res = { code = -1, signal = 0, stdout = "", stderr = tostring(err) }
      vim.schedule(function()
        job.cb(res)
      end)
    end
  end
end

---Runs a command asynchronously; at most `M.max_jobs` run at once, higher priority first.
---@param cmd string[]
---@param opts { cwd?: string, priority?: number, text?: boolean } `text = false` keeps stdout byte-exact
---@param cb fun(res: vim.SystemCompleted)
function M.run(cmd, opts, cb)
  seq = seq + 1
  local job = { cmd = cmd, cwd = opts.cwd, text = opts.text ~= false, priority = opts.priority or 0, seq = seq, cb = cb }
  local pos = #queue + 1
  for i, queued in ipairs(queue) do
    if job.priority > queued.priority then
      pos = i
      break
    end
  end
  table.insert(queue, pos, job)
  pump()
end

function M.stats()
  return { running = running, queued = #queue }
end

return M
