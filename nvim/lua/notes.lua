local date_path = '%d%d%d%d/%d%d/%d%d%.md'

local function jump(backward)
	local notes = vim.uv.fs_realpath(vim.env.notes or '')
	if not notes then
		vim.notify('No dated notes found', vim.log.levels.ERROR)
		return
	end

	local root, current = vim.api.nvim_buf_get_name(0):match('^(.*)/(' .. date_path .. ')$')
	if root and root ~= notes and vim.uv.fs_realpath(root) ~= notes then current = nil end
	local previous = backward or not current
	local paths = {}
	for path, kind in vim.fs.dir(notes, {
		depth = 3,
		plain = true,
		skip = function(dir)
			return dir:match('^%d%d%d%d$') ~= nil or dir:match('^%d%d%d%d/%d%d$') ~= nil
		end,
	}) do
		if kind == 'file' and path:match('^' .. date_path .. '$')
			and (not current or (previous and path < current) or (not previous and path > current)) then
			paths[#paths + 1] = path
		end
	end
	table.sort(paths)
	local count = current and vim.v.count1 or 1
	local target = paths[previous and #paths + 1 - count or count]
	if target then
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
