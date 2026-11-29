local date_path = '%d%d%d%d/%d%d/%d%d%.md'

local function edit_today(notes, date)
	local file = notes .. '/' .. date
	if vim.uv.fs_lstat(file) or vim.fn.bufloaded(file) == 1 then
		vim.cmd.edit(vim.fn.fnameescape(file))
		return
	end

	local result = vim.system({
		'fish', '--no-config', '-c', 'source "$argv[1]/fish/functions/note.fish"; and _note_template', vim.env.dotfiles,
	}, { text = true }):wait()
	if result.code ~= 0 then
		vim.notify("Could not generate today's note: " .. vim.trim(result.stderr), vim.log.levels.ERROR)
		return
	end

	local lines = vim.split(result.stdout, '\n', { plain = true })
	file = notes .. '/' .. table.remove(lines, 1)
	table.remove(lines)
	local loaded = vim.fn.bufloaded(file) == 1
	vim.cmd.edit(vim.fn.fnameescape(file))
	if loaded or vim.uv.fs_lstat(file) then return end
	vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
	vim.api.nvim_win_set_cursor(0, { #lines, 0 })
	vim.bo.modified = false
end

local function jump(backward)
	local notes = vim.env.notes
	if not notes or notes == '' then
		vim.notify('No dated notes found', vim.log.levels.ERROR)
		return
	end
	notes = vim.uv.fs_realpath(notes) or vim.fs.abspath(notes)

	local root, current = vim.api.nvim_buf_get_name(0):match('^(.*)/(' .. date_path .. ')$')
	if root and root ~= notes and vim.uv.fs_realpath(root) ~= notes then current = nil end
	local today = not backward and os.date('%Y/%m/%d.md')
	if today and not current then return edit_today(notes, today) end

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
	local count = current and vim.v.count1 or 1
	local target = paths[backward and #paths + 1 - count or count]
	if target and target == today then
		edit_today(notes, today)
	elseif target then
		vim.cmd.edit(vim.fn.fnameescape(notes .. '/' .. target))
	else
		local message = current and (backward and 'No previous note' or 'No next note') or 'No dated notes found'
		vim.notify(message, vim.log.levels.ERROR)
	end
end

return {
	next = function() jump(false) end,
	prev = function() jump(true) end,
}
