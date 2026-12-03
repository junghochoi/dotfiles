-- Google's git turns on feature.experimental, which clones with the reftable ref
-- format. lazy.nvim can't read reftable refs (folke/lazy.nvim#2046) and fails with
-- "branch '.invalid' not found", so clone plugins with the classic format.
do
	local n = tonumber(vim.env.GIT_CONFIG_COUNT) or 0
	vim.env["GIT_CONFIG_KEY_" .. n] = "init.defaultRefFormat"
	vim.env["GIT_CONFIG_VALUE_" .. n] = "files"
	vim.env.GIT_CONFIG_COUNT = tostring(n + 1)
end

-- Bootstrap lazy.nvim
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazypath) then
	local lazyrepo = "https://github.com/folke/lazy.nvim.git"
	local out = vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=stable", lazyrepo, lazypath })
	if vim.v.shell_error ~= 0 then
		vim.api.nvim_echo({
			{ "Failed to clone lazy.nvim:\n", "ErrorMsg" },
			{ out, "WarningMsg" },
			{ "\nPress any key to exit..." },
		}, true, {})
		vim.fn.getchar()
		os.exit(1)
	end
end
vim.opt.rtp:prepend(lazypath)

-- Make sure to setup `mapleader` and `maplocalleader` before
-- loading lazy.nvim so that mappings are correct.
-- This is also a good place to setup other settings (vim.opt)
vim.g.mapleader = " "
vim.g.maplocalleader = "\\"

-- Setup lazy.nvim
require("lazy").setup({
	spec = {
		-- import your plugins
		{ import = "plugins" },
		{ import = "plugins/google" },
	},
	-- Configure any other settings here. See the documentation for more details.
	-- colorscheme that will be used when installing plugins.
	install = { colorscheme = { "habamax" } },
	-- automatically check for plugin updates
	checker = { enabled = true , notify = false},
	change_detection = { notify = false },
})

