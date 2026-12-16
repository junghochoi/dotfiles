local M = {}

function M.copy_relative_path()
  local rel_path = vim.fn.expand('%:.')
  if rel_path == "" then
    print("No file loaded in the current buffer.")
    return
  end
  vim.fn.setreg('+', rel_path, 'c')
  print("✅ Copied relative path: " .. rel_path)
end



return M
