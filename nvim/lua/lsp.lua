vim.lsp.config('emmet_language_server', {
	cmd = { 'emmet-language-server', '--stdio' },
	filetypes = { 'html', 'css', 'javascriptreact', 'typescriptreact' },
	root_markers = { '.git' },
	init_options = { showSuggestionsAsSnippets = true },
})

vim.lsp.config('gopls', {
	cmd = { 'gopls' },
	filetypes = { 'go', 'gomod', 'gowork', 'gotmpl' },
	root_markers = { 'go.work', 'go.mod', '.git' },
})

vim.lsp.config('html', {
	cmd = { 'vscode-html-language-server', '--stdio' },
	filetypes = { 'html' },
	root_markers = { 'package.json', '.git' },
	init_options = {
		provideFormatter = true,
		embeddedLanguages = { css = true, javascript = true },
		configurationSection = { 'html', 'css', 'javascript' },
	},
})

vim.lsp.config('cssls', {
	cmd = { 'vscode-css-language-server', '--stdio' },
	filetypes = { 'css', 'scss', 'less' },
	root_markers = { 'package.json', '.git' },
	init_options = { provideFormatter = true },
})

vim.lsp.config('ts_ls', {
	cmd = { 'typescript-language-server', '--stdio' },
	filetypes = { 'javascript', 'javascriptreact', 'typescript', 'typescriptreact' },
	root_markers = { { 'tsconfig.json', 'jsconfig.json', 'package.json' }, '.git' },
	init_options = { hostInfo = 'neovim' },
})

vim.lsp.config('vimls', {
	cmd = { 'vim-language-server', '--stdio' },
	filetypes = { 'vim' },
	root_markers = { '.git' },
	init_options = { isNeovim = true, vimruntime = vim.env.VIMRUNTIME },
})

local nvim_dir = vim.fn.fnamemodify(vim.fn.resolve(debug.getinfo(1, 'S').source:sub(2)), ':p:h:h')
vim.lsp.config('lua_ls', {
	cmd = { 'lua-language-server' },
	filetypes = { 'lua' },
	root_dir = function(buf, on_dir)
		local path = vim.fn.resolve(vim.api.nvim_buf_get_name(buf))
		if vim.startswith(path, nvim_dir .. '/') then
			on_dir(nvim_dir)
		else
			on_dir(vim.fs.root(buf, { { '.luarc.json', '.luarc.jsonc' }, '.git' }))
		end
	end,
	before_init = function(_, config)
		if config.root_dir == nvim_dir then
			config.settings = {
				Lua = {
					runtime = { version = 'LuaJIT', path = { 'lua/?.lua', 'lua/?/init.lua' } },
					workspace = { library = { vim.env.VIMRUNTIME } },
				},
			}
		end
	end,
})

vim.lsp.config('perlnavigator', {
	cmd = { 'perlnavigator' },
	filetypes = { 'perl' },
	root_markers = { '.git' },
})

vim.lsp.config('pyright', {
	cmd = { 'pyright-langserver', '--stdio' },
	filetypes = { 'python' },
	root_markers = { 'pyrightconfig.json', { 'pyproject.toml', 'setup.py', 'setup.cfg', 'requirements.txt', 'Pipfile' }, '.git' },
})

vim.lsp.config('ruff', {
	cmd = { 'ruff', 'server' },
	filetypes = { 'python' },
	root_markers = { { 'pyproject.toml', 'ruff.toml', '.ruff.toml' }, '.git' },
})

vim.lsp.config('kotlin_lsp', {
	cmd = { 'kotlin-lsp', '--stdio' },
	filetypes = { 'kotlin' },
	root_markers = {
		{ 'settings.gradle', 'settings.gradle.kts' },
		{ 'build.gradle', 'build.gradle.kts', 'pom.xml' },
		'.git',
	},
})

vim.lsp.config('sourcekit', {
	cmd = { 'sourcekit-lsp' },
	filetypes = { 'swift' },
	root_markers = { { 'buildServer.json', '.bsp' }, 'Package.swift', 'compile_commands.json', '.git' },
})

vim.lsp.config('rust_analyzer', {
	cmd = { 'rust-analyzer' },
	filetypes = { 'rust' },
	root_markers = { 'rust-project.json', 'Cargo.toml' },
	workspace_required = true,
})

vim.lsp.config('clangd', {
	cmd = { 'clangd' },
	filetypes = { 'c', 'cpp', 'objc', 'objcpp' },
	root_markers = { { '.clangd', 'compile_commands.json', 'compile_flags.txt' }, '.git' },
})

vim.lsp.config('fish_lsp', {
	cmd = { 'fish-lsp', 'start' },
	filetypes = { 'fish' },
	root_markers = { 'config.fish', '.git' },
	on_attach = function(_, buf)
		if vim.bo[buf].tagfunc ~= vim.lsp.tagfunc then return end
		local functions_dir = vim.fn.expand('~/code/fish-shell/fish-shell/share/functions')
		vim.bo[buf].tagfunc = function(name, flags)
			local method = flags:find('c', 1, true) and 'textDocument/definition' or 'workspace/symbol'
			local tags = #vim.lsp.get_clients({ bufnr = buf, method = method }) > 0
				and vim.lsp.tagfunc(name, flags) or vim.NIL
			if tags ~= vim.NIL or flags ~= 'c' or vim.bo[buf].filetype ~= 'fish' then return tags end

			local filename = functions_dir .. '/' .. name .. '.fish'
			if vim.fn.filereadable(filename) == 1 then
				return { { name = name, filename = filename, cmd = '1' } }
			end
			return vim.NIL
		end
	end,
})

vim.lsp.config('bashls', {
	cmd = { 'bash-language-server', 'start' },
	filetypes = { 'bash', 'sh' },
	root_markers = { '.git' },
})

vim.lsp.config('yamlls', {
	cmd = { 'yaml-language-server', '--stdio' },
	filetypes = { 'yaml' },
	root_markers = { '.git' },
	settings = {
		yaml = {
			schemas = {
				['https://www.schemastore.org/github-workflow.json'] = {
					'/.github/workflows/*.yml',
					'/.github/workflows/*.yaml',
				},
			},
		},
	},
})

local dotfiles_dir = vim.fs.dirname(nvim_dir)
vim.filetype.add({
	filename = {
		[dotfiles_dir .. '/term/theme.json.in'] = 'jsonc',
		[dotfiles_dir .. '/vscode/settings.json'] = 'jsonc',
		[dotfiles_dir .. '/vscode/theme/theme.json'] = 'jsonc',
	},
})

vim.lsp.config('jsonls', {
	cmd = { 'vscode-json-language-server', '--stdio' },
	filetypes = { 'json', 'jsonc' },
	root_markers = { '.git' },
	init_options = { provideFormatter = true },
	settings = {
		json = {
			validate = { enable = true },
			schemas = {
				{ fileMatch = { 'package.json' }, url = 'https://www.schemastore.org/package.json' },
				-- VS Code registers the full theme schema in its own editor.
				{
					url = 'vscode://schemas/color-theme',
					schema = { type = 'object', allowComments = true, allowTrailingCommas = true },
				},
			},
		},
	},
})

vim.g.filetype_tf = 'terraform'
vim.lsp.config('terraformls', {
	cmd = { 'terraform-ls', 'serve' },
	filetypes = { 'terraform', 'terraform-vars' },
	root_markers = { '.terraform', '.git' },
})

vim.lsp.enable({ 'emmet_language_server', 'gopls', 'html', 'cssls', 'ts_ls', 'vimls', 'lua_ls', 'perlnavigator',
	'pyright', 'ruff', 'kotlin_lsp', 'sourcekit', 'rust_analyzer', 'clangd', 'fish_lsp', 'bashls', 'yamlls', 'jsonls',
	'terraformls' })
