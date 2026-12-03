-- local on_attach = function(_, bufnr)
-- 	local opts = { buffer = bufnr, noremap = true, silent = true }
-- 	local map = vim.keymap.set
-- 	map("n", "<leader>k", vim.lsp.buf.hover, opts)
-- 	map("n", "gd", vim.lsp.buf.definition, opts)
-- 	map("n", "gD", vim.lsp.buf.declaration, opts)
-- 	map("n", "gi", vim.lsp.buf.implementation, opts)
-- 	map("n", "go", vim.lsp.buf.type_definition, opts)
-- 	map("n", "<leader>r", vim.lsp.buf.references, opts)
-- 	map("n", "gs", vim.lsp.buf.signature_help, opts)
-- 	map("n", "<leader>R", vim.lsp.buf.rename, opts)
-- 	map("n", "<leader>co", vim.lsp.buf.code_action, opts)
-- 	map("n", "<leader>D", vim.lsp.buf.type_definition, opts)
-- end

local on_init = function(client, _)
  -- Disable semantic tokens if supported
  if client.supports_method("textDocument/semanticTokens") then
    client.server_capabilities.semanticTokensProvider = nil
  end
end

local capabilities = require("blink.cmp").get_lsp_capabilities()

local servers = {
  "html",
  "lua_ls",
  -- "cssls",
  -- "ts_ls",
  -- "jsonls",
  -- "pylsp",
  -- "gopls",
  -- "tailwindcss",
  -- "helm_ls",
  -- "yamlls",
  -- "terraformls",
  -- "bashls",
  -- "clangd"
}


-- lsps with default config
for _, lsp in ipairs(servers) do
  vim.lsp.config(lsp, {
    on_init = on_init,
    capabilities = capabilities
  })
end

vim.lsp.config("lua_ls", {
  settings = {
    Lua = {
      diagnostics = {
        globals = {
          'vim',
          'require'
        }
      }
    }
  }
})
vim.lsp.enable(servers)

-- Neovim never restarts a crashed server (lsp.log shows ciderlsp dying with
-- SIGBUS overnight, around when binfs swaps in the daily release).
local function restart_on_crash(name)
  local crashes = {}
  return function(code, signal, client_id)
    local client = vim.lsp.get_client_by_id(client_id)
    local stopping = client and client._is_stopping
    vim.schedule(function()
      if stopping or vim.v.exiting ~= vim.NIL or (code == 0 and (signal == 0 or signal == 15)) then
        return
      end
      local now = vim.uv.now()
      crashes = vim.tbl_filter(function(t)
        return now - t < 10 * 60 * 1000
      end, crashes)
      if #crashes >= 3 then
        vim.notify(name .. " keeps crashing; restart it with :LspStart " .. name, vim.log.levels.ERROR)
        return
      end
      table.insert(crashes, now)
      vim.notify(("%s exited (code %d, signal %d); restarting"):format(name, code, signal), vim.log.levels.WARN)
      vim.defer_fn(function()
        vim.lsp.enable(name)
      end, 1000)
    end)
  end
end

vim.lsp.config("ciderlsp", {
  -- Go syntax errors come from gofmt (plugins/nvim-lint.lua); Cider only sends its
  -- own with --request_options=enable:go_diags_syntax_problem_jungle (duplicates).
  cmd = {
    "/google/bin/releases/cider/ciderlsp/ciderlsp",
    "--tooltag=nvim-lsp",
  },
  -- Use local clangd for cpp files
  -- filetypes = { "c", "cpp", "java", "kotlin", "objc", "proto", "textpb", "go", "python", "bzl", "typescript" },
  filetypes = {"sh", "gcl",  "java", "kotlin", "objc", "proto", "textpb", "go", "python", "bzl", "typescript" },
  -- Same as google3/devtools/cider/ciderlsp/neovim/ciderlsp.lua: one client for
  -- every CitC workspace, evaluated per buffer instead of once at startup.
  root_dir = function(bufnr, on_dir)
    local fname = vim.api.nvim_buf_get_name(bufnr)
    if vim.startswith(fname, "/google/src/cloud/") or vim.startswith(fname, "/google/cog/cloud/") then
      on_dir("/google")
    end
  end,
  on_exit = restart_on_crash("ciderlsp"),
  handlers = {
    ["$/statusNotification"] = require("core.cider_status").handler,
  },
  settings = {},
})
vim.lsp.enable({ "ciderlsp" })


vim.lsp.config("clangd", {
  cmd = {"clangd"},
  -- cmd = {"clangd", "--no-blaze_cache_compile_commands"},
  root_markers = { ".citc", "compile_commands.json", "compile_flags.txt", ".clangd", ".git" },
  capabilities = capabilities,
  on_exit = restart_on_crash("clangd"),
})
vim.lsp.enable({ "clangd" })
