local M = {}

--- Shared helper function to extract, format, and copy google3 paths.
--- @param expand_modifier string The vim.fn.expand modifier (e.g., '%:p' or '%:p:h')
--- @param prepend_slashes boolean Whether to prepend '//' to the final path
--- @param path_type string Description of the path type for the success message
local function process_google3_path(expand_modifier, prepend_slashes, path_type)
  local full_path = vim.fn.expand(expand_modifier)

  if full_path == "" then
    print("No file loaded in the current buffer.")
    return
  end

  -- Search for the index where 'google3/' ends
  local _, end_index = string.find(full_path, "google3/")

  if not end_index then
    print("🛑 Error: File is not within a 'google3' directory structure.")
    return
  end

  -- Extract the relative path segment starting AFTER 'google3/'
  local relative_path = string.sub(full_path, end_index + 1)

  -- Prepend the '//' prefix if requested
  local final_path = prepend_slashes and ("//" .. relative_path) or relative_path

  -- Copy the path to the '+' register (system clipboard).
  vim.fn.setreg('+', final_path, 'c')

  -- Print a confirmation message.
  print(string.format("✅ Copied google3 %s path: %s", path_type, final_path))
end

--- Gets the current file's directory path relative to the 'google3' directory
--- and copies it to the system clipboard.
function M.copy_blaze_build_path()
  -- Note: Your original docstring mentioned starting with '//', but your code
  -- had it commented out. If you want the '//', change `false` to `true` below.
  process_google3_path('%:p:h', false, 'directory')
end

--- Gets the current file's full path relative to the 'google3' directory
--- and copies it to the system clipboard, starting with '//'.
function M.copy_google3_file_path()
  process_google3_path('%:p', false, 'file')
end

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
