local picker = require("telescope.builtin")

local M = {}

M.on_attach = function(ev)
	local opts = { silent = true, remap = false, buffer = ev.buf }
	-- Info popup
	vim.keymap.set("n", "K", vim.lsp.buf.hover, opts) -- Inspect

	-- Jump
	vim.keymap.set("n", "gd", vim.lsp.buf.definition, opts)
	vim.keymap.set("n", "gr", function()
		picker.lsp_references({ include_declaration = false })
	end, opts)
	-- Overlaps with Find Spelling
	-- vim.keymap.set("n", "<leader>fs", picker.lsp_document_symbols, opts) -- find symbols

	-- Diagnostics
	vim.keymap.set("n", "<leader>d", vim.diagnostic.open_float, opts)
	vim.keymap.set("n", "<leader>fd", picker.diagnostics, opts) -- Find diagnostics
	vim.keymap.set("n", "]d", function()
		vim.diagnostic.jump({ count = 1, float = true })
	end, opts)
	vim.keymap.set("n", "[d", function()
		vim.diagnostic.jump({ count = -1, float = true })
	end, opts)

	-- Actions
	vim.keymap.set("n", "<leader>r", vim.lsp.buf.rename, opts)
	vim.keymap.set("n", "<leader>c", vim.lsp.buf.code_action, opts)

	-- Toggle inlay Hints
	vim.keymap.set("n", "<leader>th", function()
		vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled({}))
	end)

	for _, method in ipairs({ "textDocument/diagnostic", "workspace/diagnostic" }) do
		local default_diagnostic_handler = vim.lsp.handlers[method]
		vim.lsp.handlers[method] = function(err, result, context, config)
			if err ~= nil and err.code == -32802 then
				return
			end
			return default_diagnostic_handler(err, result, context, config)
		end
	end
end

M.setup = function()
	-- Advertise blink.cmp's expanded LSP capabilities (snippet support, item
	-- resolve, etc.) to every server. Without this, servers like rust_analyzer
	-- will send fewer or no completion candidates because they think the
	-- client cannot handle them.
	vim.lsp.config("*", {
		capabilities = require("blink.cmp").get_lsp_capabilities(nil, true),
	})

	-- Neovim calls any {% %} template htmldjango, so the html server only sees
	-- plain .html files by default and the Tera views get no hover, completion
	-- or embedded-language support at all.
	vim.lsp.config("html", {
		filetypes = { "html", "htmldjango" },
	})

	vim.lsp.config("lua_ls", {
		settings = {
			Lua = {
				-- make the language server recognize "vim" global
				diagnostics = {
					globals = { "vim" },
				},
				completion = {
					callSnippet = "Replace",
				},
			},
		},
	})

	vim.lsp.config("ty", {
		cmd = { "ty", "server" },
		filetypes = { "python" },
		root_dir = vim.fs.dirname(vim.fs.find({ "pyproject.toml", ".git" }, { upward = true })[1]),
		settings = {
			python = {
				-- Ensure ty knows where to look for your dependencies
				venvPath = ".",
				venv = ".venv",
				analysis = {
					autoSearchPaths = true,
					useLibraryCodeForTypes = true,
					typeCheckingMode = "strict",
				},
			},
		},
	})
	vim.lsp.config("wgsl_analyzer", {
		settings = {
			["wgsl-analyzer"] = {
				diagnostics = {
					typeErrors = true,
					nagaParsingErrors = true,
					nagaValidationErrors = true,
					nagaVersion = "main",
				},
				inlayHints = {
					enabled = true,
					typeHints = true,
					parameterHints = true,
					structLayoutHints = true,
					typeVerbosity = "compact",
				},
				typing = {
					continueCommentsOnNewline = true,
				},
			},
		},
	})

	-- Enable LSP servers for Neovim 0.11+
	-- "tsc" is the native TypeScript 7 server (`tsc --lsp`), which falls back to the global tsc
	local ts_server = vim.g.lsp_typescript_server or "tsc" -- "tsc", "ts_ls" or "vtsls" for TypeScript
	vim.lsp.enable({
		ts_server,
		"eslint",
		"biome",
		"ty",
		"html",
		"cssls", -- css/scss/less, from the same vscode-langservers-extracted
		"emmet_language_server", -- Emmet abbreviations in html/htmldjango/css/jsx
		"marksman", -- Markdown
		"angularls",
		"svelte",
		"wgsl_analyzer", -- Broken with Bevy?
		"pylsp",
		"lua_ls",
		"rust_analyzer",
		"jsonls",
		"gopls",
		"terraformls",
		"yamlls",
		"bashls",
		"dockerls",
		"fish_lsp",
		"taplo",
	})

	-- Change the Diagnostic symbols in the sign column (gutter)
	vim.diagnostic.config({
		virtual_lines = false,
		signs = {
			text = {
				[vim.diagnostic.severity.ERROR] = " ",
				[vim.diagnostic.severity.WARN] = " ",
				[vim.diagnostic.severity.HINT] = "󰠠 ",
				[vim.diagnostic.severity.INFO] = " ",
			},
			numhl = {
				[vim.diagnostic.severity.ERROR] = "",
				[vim.diagnostic.severity.WARN] = "",
				[vim.diagnostic.severity.HINT] = "",
				[vim.diagnostic.severity.INFO] = "",
			},
		},
	})
end

return M
