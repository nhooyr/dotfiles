vim.lsp.config('emmet_language_server', {
	cmd = { 'emmet-language-server', '--stdio' },
	filetypes = { 'html', 'css', 'javascriptreact', 'typescriptreact' },
	root_markers = { '.git' },
})

vim.lsp.config('gopls', {
	cmd = { 'gopls' },
	filetypes = { 'go', 'gomod', 'gowork', 'gotmpl' },
	root_markers = { 'go.work', 'go.mod', '.git' },
})

vim.lsp.enable({ 'emmet_language_server', 'gopls' })
