local filename_end = [[\f*$]]

local function before_cursor()
	return vim.api.nvim_get_current_line():sub(1, vim.api.nvim_win_get_cursor(0)[2])
end

local function complete(findstart, base)
	if findstart == 1 then return vim.fn.match(before_cursor(), filename_end) end

	local file = vim.api.nvim_buf_get_name(0)
	if file == '' or vim.bo.buftype ~= '' or base:match('^[/~$]') then
		return vim.fn.getcompletion(base, 'file', true)
	end

	local prefix = vim.fs.dirname(file):gsub('/$', '') .. '/'
	local files = vim.fn.getcompletion(vim.fn.fnameescape(prefix) .. base, 'file', true)
	for i, path in ipairs(files) do
		files[i] = path:sub(#prefix + 1)
	end
	return files
end

local function start(before)
	before = before or before_cursor()
	local column = vim.fn.match(before, filename_end) + 1
	vim.fn.complete(column, complete(0, before:sub(column)))
end

local function space()
	if vim.fn.pumvisible() == 0 then
		local before = before_cursor()
		if vim.fn.match(before, [[\f*/\f*$]]) >= 0 then return start(before) end
		vim.cmd.set('spell')
	end
	vim.api.nvim_feedkeys(vim.keycode('<C-n>'), 'in', false)
end

return { complete = complete, start = start, space = space }
