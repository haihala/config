-- Prefer biome everywhere it can format, but never override a repo that has
-- opted into prettier. conform's biome formatter adapts --indent-style and
-- --indent-width to the buffer when no biome.json exists, so it follows the
-- editor rather than imposing biome's tab default.
local prettier_configs = {
	".prettierrc",
	".prettierrc.json",
	".prettierrc.json5",
	".prettierrc.yml",
	".prettierrc.yaml",
	".prettierrc.js",
	".prettierrc.cjs",
	".prettierrc.mjs",
	".prettierrc.ts",
	".prettierrc.toml",
	"prettier.config.js",
	"prettier.config.cjs",
	"prettier.config.mjs",
	"prettier.config.ts",
}

local function biome_allowed(_, ctx)
	if vim.fs.find(prettier_configs, { path = ctx.dirname, upward = true })[1] then
		return false
	end
	-- prettier also reads a "prettier" key out of package.json
	local pkg = vim.fs.find("package.json", { path = ctx.dirname, upward = true })[1]
	if pkg then
		local ok, data = pcall(vim.json.decode, table.concat(vim.fn.readfile(pkg), "\n"))
		if ok and type(data) == "table" and data.prettier ~= nil then
			return false
		end
	end
	return true
end

-- Stylesheets: biome when allowed, prettier otherwise.
local styles = { "biome", "prettierd", "prettier" }

-- Prettier owns these outright. Biome has no markdown, yaml or vue support,
-- and its html support is still experimental.
local prettier_only = { "prettierd", "prettier" }
local prettier = { "biome-check", "prettierd", "prettier" }

-- Loco mailer templates are named html.t. Prettier picks its parser from the
-- file extension and has no idea what .t is, so it bails with
-- UndefinedParserError. prettierd accepts no CLI flags at all, so it can't be
-- told either -- these files have to go to plain prettier, which conform can
-- hand an explicit parser via the ext_parsers option below.
local function html_formatters(bufnr)
	if vim.api.nvim_buf_get_name(bufnr):match("%.t$") then
		return { "prettier" }
	end
	return prettier_only
end

-- Python: pick the toolchain a project has opted into, found by walking up
-- from the buffer. Ruff is the default for projects with no opinion.
local function file_has(path, patterns)
	local ok, lines = pcall(vim.fn.readfile, path)
	if not ok then
		return false
	end
	local text = table.concat(lines, "\n")
	for _, pattern in ipairs(patterns) do
		if text:find(pattern) then
			return true
		end
	end
	return false
end

local function python_project(dirname)
	local pyproject = vim.fs.find("pyproject.toml", { path = dirname, upward = true })[1]
	if pyproject then
		if file_has(pyproject, { "%[tool%.black%]" }) then
			local isort = file_has(pyproject, { "%[tool%.isort%]" })
			return isort and { "isort", "black" } or { "black" }
		end
		if file_has(pyproject, { "%[tool%.ruff[%].]" }) then
			return { "ruff_fix", "ruff_format" }
		end
	end
	if vim.fs.find({ "ruff.toml", ".ruff.toml" }, { path = dirname, upward = true })[1] then
		return { "ruff_fix", "ruff_format" }
	end
	-- Only setup.cfg/tox.ini: pycodestyle reads [pycodestyle] from those, not
	-- from .flake8. A bare [flake8] section doesn't pick autopep8 (ruff then).
	local cfgs = vim.fs.find({ "setup.cfg", "tox.ini" }, { path = dirname, upward = true, limit = math.huge })
	for _, cfg in ipairs(cfgs) do
		if file_has(cfg, { "%[pycodestyle%]", "%[autopep8%]" }) then
			return { "autopep8" }
		end
	end
	return nil
end

local function python_formatters(bufnr)
	local conform = require("conform")
	local function usable(names)
		for _, name in ipairs(names) do
			if not conform.get_formatter_info(name, bufnr).available then
				return false
			end
		end
		return true
	end

	local dirname = vim.fs.dirname(vim.api.nvim_buf_get_name(bufnr))
	local project = python_project(dirname)
	if project and usable(project) then
		return project
	end
	if not project and usable({ "ruff_fix", "ruff_format" }) then
		return { "ruff_fix", "ruff_format" }
	end
	-- Project's tools are missing (or it has no opinion and ruff is absent):
	-- use one style set only: isort+black, else autopep8.
	if usable({ "black" }) then
		return usable({ "isort" }) and { "isort", "black" } or { "black" }
	end
	if usable({ "autopep8" }) then
		return { "autopep8" }
	end
	return {}
end

require("conform").setup({
	formatters_by_ft = {
		lua = { "stylua" },
		-- Conform will run multiple formatters sequentially
		go = { "goimports", "gofmt" },
		-- You can also customize some of the format options for the filetype
		rust = { "rustfmt", lsp_format = "fallback" },
		-- You can use a function here to determine the formatters dynamically
		python = python_formatters,
		markdown = prettier_only,
		html = html_formatters,
		-- Neovim calls any {% %} template htmldjango, whatever the engine. Tera
		-- is a Jinja dialect, so djlint's jinja profile is the right fit; see
		-- the djlint formatter options below.
		htmldjango = { "djlint" },
		jinja = { "djlint" },
		css = styles,
		scss = styles,
		vue = prettier_only,
		-- conform matches compound filetypes component by component, so this
		-- also covers yaml.docker-compose and yaml.gitlab from settings.lua
		yaml = prettier_only,
		typescript = prettier,
		javascript = prettier,
		typescriptreact = prettier,
		javascriptreact = prettier,
		json = prettier,
		jsonc = prettier,
		-- As of writing, biome is experimental in sveltekit
		svelte = { "prettierd", "prettier" },

		["terraform-vars"] = { "terraform_fmt" },
		terraform = { "terraform_fmt" },

		sh = { "shfmt" },
		bash = { "shfmt" },
		zsh = { "shfmt" },
		fish = { "fish_indent" },

		-- Use the "*" filetype to run formatters on all filetypes.
		-- ["*"] = { "codespell" },

		-- Use the "_" filetype to run formatters on filetypes that don't
		-- have other formatters configured.
		["_"] = { "trim_whitespace" }, -- trim_whitespace is built-in to conform.nvim
	},
	formatters = {
		-- Only sort imports; style fixes are the project's call
		-- (args replaced wholesale: --select must follow the "check" subcommand)
		ruff_fix = {
			args = {
				"check",
				"--select",
				"I",
				"--fix",
				"--force-exclude",
				"--exit-zero",
				"--no-cache",
				"--stdin-filename",
				"$FILENAME",
				"-",
			},
		},
		biome = { condition = biome_allowed },
		["biome-check"] = { condition = biome_allowed },
		prettier = {
			options = {
				-- .t is loco's mailer template extension
				ext_parsers = { t = "html" },
			},
		},
		djlint = {
			-- djlint has a real tera profile, so use it rather than jinja.
			-- Indent 2 to match prettier, since djlint defaults to 4. It also
			-- strips every blank line by default (--max-blank-lines 0), so
			-- allow one, which is what prettier does: keep single spacers,
			-- collapse longer runs. --max-line-length decides when djlint
			-- joins tags back onto one line; its 120 default would undo the
			-- wrapping done at textwidth=80 on every save.
			prepend_args = {
				"--profile",
				"tera",
				"--indent",
				"2",
				"--max-blank-lines",
				"1",
				"--max-line-length",
				"80",
			},
		},
		shfmt = {
			prepend_args = { "-i", "2", "-ci" },
		},
	},
	default_format_opts = {
		stop_after_first = true,
		lsp_format = "fallback",
	},
	format_on_save = function(bufnr)
		return {
			timeout_ms = 2000,
			-- python runs a chain (e.g. ruff_fix then ruff_format)
			stop_after_first = vim.bo[bufnr].filetype ~= "python",
		}
	end,
})
