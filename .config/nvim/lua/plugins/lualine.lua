return {
	"nvim-lualine/lualine.nvim",
	dependencies = { "nvim-tree/nvim-web-devicons" },
	opts = {
		options = {
			theme = "auto",
			component_separators = { left = "│", right = "│" },
			section_separators = { left = "", right = "" },
		},
		sections = {
			lualine_a = { "mode" },
			lualine_b = {
				{
					"filename",
					path = 3,
				},
			},
			lualine_c = {},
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
