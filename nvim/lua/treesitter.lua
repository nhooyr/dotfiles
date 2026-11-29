local languages = { 'go', 'markdown' }
local group = vim.api.nvim_create_augroup('treesitter', { clear = true })

local function add_undo(buf, command)
	local buffer = vim.b[buf]
	local undo = buffer.undo_ftplugin or ''
	if not undo:find(command, 1, true) then
		buffer.undo_ftplugin = (undo == '' and '' or undo .. ' | ') .. command
	end
end

local function set_folds(win)
	local options = vim.wo[win][0]
	options.foldexpr = 'v:lua.vim.treesitter.foldexpr()'
	options.foldmethod = 'expr'
	add_undo(vim.api.nvim_win_get_buf(win), "for win in win_findbuf(bufnr()) | "
		.. "call win_execute(win, 'setlocal foldmethod< foldexpr<') | endfor")
end

vim.api.nvim_create_autocmd('FileType', {
	group = group,
	pattern = languages,
	callback = function(event)
		if not vim.g.loaded_nvim_treesitter then vim.cmd.packadd('nvim-treesitter') end
		if not vim.treesitter.language.add(event.match) then return end
		vim.treesitter.start(event.buf)
		add_undo(event.buf, 'call v:lua.vim.treesitter.stop()')
		vim.bo[event.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
		vim.b[event.buf].undo_indent = vim.b[event.buf].undo_indent or 'setlocal indentexpr<'
		for _, win in ipairs(vim.fn.win_findbuf(event.buf)) do
			set_folds(win)
		end
		-- doautoall uses a temporary window to reach hidden buffers.
		if vim.fn.win_gettype() ~= 'autocmd' then return end
		vim.api.nvim_clear_autocmds({ group = group, event = 'BufWinEnter', buffer = event.buf })
		vim.api.nvim_create_autocmd('BufWinEnter', {
			group = group, buffer = event.buf, once = true,
			callback = function()
				if vim.tbl_contains(languages, vim.bo.filetype) then set_folds(0) end
			end,
		})
	end,
})

local function install()
	local treesitter = require('nvim-treesitter')
	assert(treesitter.install(languages):wait(300000), 'Parser installation failed')
	assert(treesitter.update(languages):wait(300000), 'Parser update failed')
	-- A first install can create a runtime directory that was cached as absent.
	vim.o.runtimepath = vim.o.runtimepath
	vim.cmd('silent doautoall <nomodeline> treesitter FileType')
end

return install
