return {
	"nvim-treesitter/nvim-treesitter",
	-- The default branch is now `main`, a rewrite without nvim-treesitter.configs.
	branch = "master",

	-- The 'build' command is crucial. It tells lazy.nvim to run the
	-- ':TSUpdate' command automatically after a fresh installation or update,
	-- which is what compiles the necessary language parsers.
	build = ":TSUpdate",
  dependencies = {
    "smartpde/tree-sitter-cpp-google"
  },

	-- Run the configuration function when Neovim starts.
	config = function()
    -- require("tree-sitter-cpp-google").setup()
		-- Upstream tree-sitter-go parses Go 1.26 new(expr), e.g. new("x"), as an ERROR.
		-- Pinned to the fix in https://github.com/tree-sitter/tree-sitter-go/pull/202
		-- (upstream HEAD + fix); drop once merged. `:TSUpdate go` applies a change here.
		require("nvim-treesitter.parsers").get_parser_configs().go.install_info.revision =
			"e97394289ad02c28ca4c60ad1ed2673b9cb90661"

		local configs = require("nvim-treesitter.configs")

		configs.setup({
			-- Specify which parsers to automatically install (language names).
			-- This is what you were working on with 'vim' and 'vimdoc'.
			ensure_installed = {
				"lua",
				"vim",
				"vimdoc",
				"go",
				"json",
				"html",
				"css",
				"markdown",
				"markdown_inline",
			},

			-- Install parsers synchronously (recommended).
			sync_install = true,

			-- Enable the Tree-sitter modules you want:
			highlight = {
				enable = true, -- Enables syntax highlighting
				additional_vim_regex_highlighting = false,
			},
			-- indent = {
			-- 	enable = true, -- Enables smart indentation
			-- },

			-- Optional: Enable the 'textobjects' module, which is another plugin.
			-- You would usually configure this in a separate plugin entry,
			-- but this shows how to integrate it if you had the dependency.
			-- textobjects = { enable = true },
		})
	end,
}

