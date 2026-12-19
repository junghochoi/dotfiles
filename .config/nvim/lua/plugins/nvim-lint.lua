return {
	"mfussenegger/nvim-lint",
	event = {
		"BufReadPre",
		"BufNewFile",
	},
	config = function()
		local lint = require("lint")

		-- gofmt is the real Go parser: syntax errors on every edit, in ~15 ms, offline.
		-- Without -e it reports one error per line, which hides cascades.
		lint.linters.gofmt = {
			cmd = "gofmt",
			args = { "-l" },
			stdin = true,
			stream = "stderr",
			ignore_exitcode = true,
			parser = require("lint.parser").from_pattern(
				"^<standard input>:(%d+):(%d+): (.*)$",
				{ "lnum", "col", "message" },
				nil,
				{ source = "gofmt", severity = vim.diagnostic.severity.ERROR }
			),
		}

		lint.linters_by_ft = {
			-- markdown = { "vale" },
			-- terraform = { "tflint" },
			-- yaml = { "yamllint" },
			-- helm = { "yamllint" }, -- could use custom helm linters if available
			-- k8s = { "kubeval" },
			-- python = { "flake8", "mypy", "pylint" },
			-- java = { "checkstyle" }, -- optionally 'pmd', 'spotbugs'
			-- javascript = { "eslint" },
			-- typescript = { "eslint" },
			-- cpp = { "cpplint" },
			-- json = { "jsonlint" },
			-- sh = { "shellcheck" },
			-- dockerfile = { "hadolint" },
			-- html = { "tidy" },
			-- css = { "stylelint" },
			go = vim.fn.executable("gofmt") == 1 and { "gofmt" } or nil,
			bash = { "bash" },
			tflint = { "tflint" },
		}

		local group = vim.api.nvim_create_augroup("nvim_lint", { clear = true })
		vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost" }, {
			group = group,
			callback = function()
				lint.try_lint()
			end,
		})
		-- Each lint spawns a process (~10 ms of editor time), so bursts of edits
		-- (holding x, repeating .) collapse into one run 250 ms after the last edit.
		local timer = assert(vim.uv.new_timer())
		vim.api.nvim_create_autocmd({ "InsertLeave", "TextChanged" }, {
			group = group,
			callback = function(args)
				timer:stop()
				timer:start(250, 0, vim.schedule_wrap(function()
					if vim.api.nvim_get_current_buf() == args.buf then
						lint.try_lint()
					end
				end))
			end,
		})
	end,
}
