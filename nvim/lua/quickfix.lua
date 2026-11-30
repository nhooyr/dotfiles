local fn = vim.fn
local kinds = { e = 'error', w = 'warning', i = 'info', n = 'note' }

local function display_path(path, abbreviate)
	if path:sub(1, 1) ~= '/' then return path end
	path = fn.fnamemodify(path, ':.')
	if not abbreviate or path:sub(1, 1) ~= '/' then return path end
	return require('dirali').shorten(path)
end

local function lvim()
	vim.cmd.lclose()
	local path = vim.api.nvim_buf_get_name(0)
	local file = require('dirali').shorten(path)
	local pattern = fn.getreg('/')
	-- lvimgrep creates a list even on failure. Search with a separate window's list.
	local win = vim.api.nvim_open_win(0, false, {
		relative = 'editor', row = 0, col = 0, width = 1, height = 1, hide = true, noautocmd = true,
	})
	local ok, result = pcall(vim.api.nvim_win_call, win, function()
		vim.cmd('silent noautocmd lvim //j %')
		return fn.getloclist(0, { items = 0 }).items
	end)
	vim.api.nvim_win_close(win, true)
	if not ok then
		local code, message = result:match('(E%d+): ([^\n]+)')
		if code == 'E480' then message = ('No matches for /%s/ in %s'):format(pattern, file) end
		vim.api.nvim_echo({ { 'lvim: ' .. (message or 'Search failed'), 'ErrorMsg' } }, true, {})
		return
	end
	local title = (':lvim /%s/ %s'):format(pattern, file)
	local context = path:sub(1, 1) == '/' and { cwd = vim.fs.dirname(path) } or nil
	fn.setloclist(0, {}, ' ', { items = result, title = title, context = context })
	vim.cmd('silent lfirst')
	vim.cmd.lopen()
end

local function toggle_location_list()
	local list = fn.getloclist(0, { winid = 0, id = 0 })
	if list.winid ~= 0 then
		vim.cmd.lclose()
	elseif list.id ~= 0 then
		vim.cmd.lopen()
	else
		lvim()
	end
end

local function range(first, last)
	return last > 0 and last ~= first and first .. '-' .. last or tostring(first)
end

local function directory(buf)
	buf = buf or vim.api.nvim_get_current_buf()
	local list = fn.getqflist({ context = 0, qfbufnr = 0 })
	if list.qfbufnr ~= buf then
		local win = fn.bufwinid(buf)
		if win == -1 then return nil end
		list = fn.getloclist(win, { context = 0 })
	end
	if type(list.context) == 'table' and type(list.context.cwd) == 'string' then
		return list.context.cwd
	end
end

local function title()
	local text = vim.w.quickfix_title
	-- Lvim already formatted the filename and saved the regex verbatim.
	if not text or vim.startswith(text, ':lvim /') then return text or '' end
	text = text:gsub('^:vgrep(%s)', ':grep%1'):gsub('^Find([gf]?%s)', ':Find%1')
	local shorten = require('dirali').shorten
	text = text:gsub([[(['"])(.-)%1]], function(quote, path)
		return quote .. shorten(path) .. quote
	end)
	local cwd = directory()
	return (cwd and shorten(cwd) .. ' && ' or '') .. text:gsub([[/[^%s'"]+]], shorten)
end

local function fmt(info)
	local request = { id = info.id, items = 0 }
	local location = info.quickfix == 0
	local items = (location and fn.getloclist(info.winid, request) or fn.getqflist(request)).items
	local names, help_names, lines = {}, {}, {}
	for i = info.start_idx, info.end_idx do
		local item = items[i]
		if item.lnum <= 0 then
			lines[#lines + 1] = ''
		else
			local help = item.type == '\1'
			local cache = help and help_names or names
			local name = item.module ~= '' and item.module or cache[item.bufnr]
			if not name then
				name = item.bufnr == 0 and '' or fn.bufname(item.bufnr)
				if help then name = fn.fnamemodify(name, ':t')
				else name = display_path(name, location) end
				cache[item.bufnr] = name
			end
			local position = range(item.lnum, item.end_lnum)
			local kind = help and '' or (kinds[item.type:lower()] or item.type)
			if item.nr > 0 then
				if kind == '' and not help then kind = 'error' end
				kind = kind .. (' %3d'):format(item.nr)
			end
			if kind ~= '' then position = position .. ' ' .. kind end
			local text = item.text:gsub('^[ \t]*', ''):gsub('\n%s*', ' ')
			lines[#lines + 1] = name .. '|' .. position .. '| ' .. text
		end
	end
	return lines
end

return {
	fmt = fmt,
	title = title,
	directory = directory,
	lvim = lvim,
	toggle_location_list = toggle_location_list,
}
