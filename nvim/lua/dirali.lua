local names = vim.env.DIRALIS
if not names then
	vim.cmd.echoerr('"DIRALIS is not set"')
elseif not (':' .. names .. ':'):find(':HOME:', 1, true) then
	vim.cmd.echoerr('"DIRALIS must include HOME"')
end

local aliases = {}
local function add_alias(directory, label)
	-- Match a whole directory, so /repo never abbreviates /repository.
	local prefix = directory == '/' and '/' or directory .. '/'
	aliases[#aliases + 1] = { directory = directory, prefix = prefix, label = label }
end

for name in names:gmatch('[^:]+') do
	local directory = vim.env[name]
	if directory and directory ~= '' and vim.fn.isdirectory(directory) == 1 then
		directory = vim.fs.normalize(vim.fn.fnamemodify(directory, ':p'), { expand_env = false })
		local label = name == 'HOME' and '~' or '$' .. name
		add_alias(directory, label)
		local resolved = vim.fn.resolve(directory)
		if resolved ~= directory then add_alias(resolved, label) end
	end
end

local function shorten(path)
	local result, longest = path, -1
	for _, alias in ipairs(aliases) do
		local directory, prefix = alias.directory, alias.prefix
		local suffix
		if path == directory then
			suffix = ''
		elseif path:sub(1, #prefix) == prefix then
			suffix = '/' .. path:sub(#prefix + 1)
		end
		if suffix and #directory > longest then
			result, longest = alias.label .. suffix, #directory
		end
	end
	return result
end

local function filename()
	if vim.bo.filetype == 'netrw' and vim.b.netrw_curdir then
		return vim.fn.strtrans(shorten(vim.b.netrw_curdir))
	end
	local path = vim.api.nvim_buf_get_name(0)
	local shortened = shorten(path)
	-- Keep Neovim's own labels for unnamed and special buffers.
	if shortened == path and (path == '' or vim.bo.buftype ~= '') then
		return vim.api.nvim_eval_statusline('%f', {}).str
	end
	return vim.fn.strtrans(shortened)
end

return { shorten = shorten, filename = filename }
