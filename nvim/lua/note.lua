local date_path = '%d%d%d%d/%d%d/%d%d%.md'
local date_format = '%Y/%m/%d.md'

local function notes_directory()
	local notes = vim.env.notes
	if notes and notes ~= '' then
		return vim.uv.fs_realpath(notes) or vim.fs.abspath(notes)
	end
	vim.notify('No dated notes found', vim.log.levels.ERROR)
end

local function edit_today(notes, now)
	local file = notes .. '/' .. os.date(date_format, now)
	local buf = vim.fn.bufnr(file)
	if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
		vim.api.nvim_set_current_buf(buf)
		return
	end
	vim.cmd.edit(vim.fn.fnameescape(file))
	if vim.uv.fs_lstat(file) then return end

	local lines = { os.date('# %B %d, %Y', now), os.date('* %A *', now), '', '' }
	vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
	vim.api.nvim_win_set_cursor(0, { #lines, 0 })
	vim.bo.modified = false
end

local function jump(direction, count)
	local notes = notes_directory()
	if not notes then return end

	local root, current = vim.api.nvim_buf_get_name(0):match('^(.*)/(' .. date_path .. ')$')
	if direction == 'latest' or (root and root ~= notes and vim.uv.fs_realpath(root) ~= notes) then current = nil end
	local backward = direction ~= 'next'
	local now = not backward and os.time()
	local today = now and os.date(date_format, now)
	if today and not current then return edit_today(notes, now) end

	local paths = {}
	for path, kind in vim.fs.dir(notes, {
		depth = 3,
		plain = true,
		skip = function(dir)
			return dir:match('^%d%d%d%d$') ~= nil or dir:match('^%d%d%d%d/%d%d$') ~= nil
		end,
	}) do
		if kind == 'file' and path:match('^' .. date_path .. '$')
			and (not current or (backward and path < current) or (not backward and path > current)) then
			paths[#paths + 1] = path
		end
	end
	if today and today > current and not vim.uv.fs_lstat(notes .. '/' .. today) then
		paths[#paths + 1] = today
	end
	table.sort(paths)
	count = current and count or 1
	local target = paths[backward and #paths + 1 - count or count]
	if target and target == today then
		edit_today(notes, now)
	elseif target then
		local file = notes .. '/' .. target
		if vim.fn.bufnr(file) ~= vim.api.nvim_get_current_buf() then vim.cmd.edit(vim.fn.fnameescape(file)) end
	else
		local message = current and (backward and 'No previous note' or 'No next note') or 'No dated notes found'
		vim.notify(message, vim.log.levels.ERROR)
	end
end

return {
	latest = function() jump('latest', 1) end,
	next = function(count) jump('next', count) end,
	prev = function(count) jump('prev', count) end,
}
