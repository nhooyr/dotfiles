local plugins, update_parsers
local installing = arg and arg[1] == 'install'

vim.api.nvim_create_user_command('Plug', function()
	vim.pack.add(plugins, { confirm = false })
	vim.pack.update(nil, { force = true })
	vim.loader.reset()
	update_parsers()
end, {})

if vim.fn.exists(':Undotree') == 0 then
	vim.api.nvim_create_user_command('Undotree', function()
		vim.cmd.packadd('nvim.undotree')
		vim.cmd.Undotree()
	end, {})
end

local copilot_group = vim.api.nvim_create_augroup('copilot_warmup', { clear = true })
vim.fn.timer_stop(vim.g.copilot_timer or -1)
vim.g.copilot_timer = nil
local function load_copilot(event)
	vim.fn.timer_stop(vim.g.copilot_timer or -1)
	vim.g.copilot_timer = nil
	vim.api.nvim_clear_autocmds({ group = copilot_group })
	vim.cmd.packadd('copilot.vim')
	vim.fn['copilot#Init']()
	vim.fn['copilot#OnFileType']()
	if event and event.event == 'InsertEnter' then vim.fn['copilot#util#Defer']('copilot#OnInsertEnter') end
	local function check_auth(result)
		if result.status == 'NotSignedIn' then
			vim.api.nvim_echo({ { 'Copilot: Not signed in. Run :Copilot setup.' } }, true, { err = true })
		end
	end
	vim.fn['copilot#util#Defer']('copilot#Request', 'checkStatus', vim.empty_dict(), vim.schedule_wrap(check_auth))
end
if not vim.g.loaded_copilot and not installing then
	for event, pattern in pairs({ InsertEnter = '*', CmdUndefined = 'Copilot' }) do
		vim.api.nvim_create_autocmd(event, { group = copilot_group, pattern = pattern, callback = load_copilot })
	end
	local function warm_copilot()
		vim.g.copilot_timer = vim.fn.timer_start(100, function() load_copilot() end)
	end
	if vim.v.vim_did_enter == 0 then
		vim.api.nvim_create_autocmd('VimEnter', { group = copilot_group, once = true, callback = warm_copilot })
	else
		warm_copilot()
	end
end

plugins = {
	{ src = 'https://github.com/nhooyr/copilot.vim.git', version = 'aqsnow' },
	{ src = 'https://github.com/nvim-treesitter/nvim-treesitter.git', version = 'main' },
	{ src = 'https://github.com/mityu/vim-applescript.git', version = 'master' },
}

local function applescript()
	return 'applescript', function() vim.cmd.packadd('vim-applescript') end
end

local function detect_shebang(buf, basename)
	local first = vim.fn.getbufline(buf, 1)[1]
	return first ~= nil and first:match('^#!.*[/%s]([^/%s]+)%s*$') == basename
end

vim.filetype.add({
	extension = { applescript = applescript, scpt = applescript },
	pattern = {
		['.*'] = { function(_, buf)
			if detect_shebang(buf, 'osascript') then return applescript() end
		end, { priority = -math.huge } },
	},
})

local source = vim.fn.resolve(debug.getinfo(1, 'S').source:sub(2))
local config_dir = vim.fn.fnamemodify(source, ':p:h:h')
if vim.api.nvim_list_runtime_paths()[1] ~= config_dir then
	vim.opt.runtimepath:prepend({ vim.fn.escape(config_dir, ',') })
end
vim.o.packlockfile = config_dir .. '/pack-lock.json'
update_parsers = require('treesitter')

if installing then vim.cmd.Plug() end

return { config_dir = config_dir }
