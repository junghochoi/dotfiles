return {
	"nvim-lualine/lualine.nvim",
	dependencies = { "nvim-tree/nvim-web-devicons" },
	opts = {
		options = {
			theme = "ayu_dark",
		},
		sections = {
			lualine_a = { "mode" },
			lualine_b = {
				{
					"filename",
					path = 3,
				},
			},
			lualine_c = {
				{
					function()
						return require("core.cider_status").statusline()
					end,
					color = function()
						return require("core.cider_status").color()
					end,
				},
				{
					function()
						return require("core.blaze").statusline()
					end,
					color = function()
						return require("core.blaze").color()
					end,
				},
			},
			lualine_x = { "branch", "diff", "diagnostics" },
			lualine_y = { "lsp_status" },
			lualine_z = {},
		},

		inactive_sections = {
			lualine_a = {},
			lualine_b = { { "filename", path = 3 } }, 
			lualine_c = {},
			lualine_x = {},
			lualine_y = {},
			lualine_z = {},
		},
	},
}
