require("config.lazy")  -- Installs Lazy
require("config.lspconfig") -- Configures LSP
require("core.options") -- Configure Vim Options
require("core.mappings") -- Configure key mappings
require("core.blaze").setup() -- :BlazeBuild and blaze build on save for google3 Go
