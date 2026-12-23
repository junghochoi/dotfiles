return {
  {
    "catppuccin/nvim",
    name = "catppuccin",
    priority = 1000,
    opts = {
      transparent_background = true,
      integrations = {
        gitsigns = true,
        neotree = true,
        treesitter = true,
        telescope = true,
        which_key = true,
      },
    },
  },
  {
    "neanias/everforest-nvim",
    name = "everforest",
    priority = 1000,
    config = function()
      require("everforest").setup({
        background = "medium",
        transparent_background_level = 1,
      })
    end,
  },
  { "folke/tokyonight.nvim", name = "tokyonight", priority = 1000 },
  { "ellisonleao/gruvbox.nvim", name = "gruvbox", priority = 1000 },
}
