local work_dir = vim.fn.stdpath("config") .. "-work"
if vim.uv.fs_stat(work_dir) then
	vim.g.work_config_dir = work_dir
	vim.opt.rtp:append(work_dir)
	pcall(require, "work.pre_lazy")
end

require("config.lazy") -- Installs Lazy
require("config.lspconfig") -- Configures LSP
require("core.options") -- Configure Vim Options
require("core.mappings") -- Configure key mappings

if vim.g.work_config_dir then
	require("work")
end
