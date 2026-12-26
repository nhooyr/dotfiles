local staged_heading = '# Changes to be committed:'

local function staged_block(preview)
	local chunk_size = 64
	local lines = vim.api.nvim_buf_get_lines(0, 0, chunk_size, false)
	local prefill = lines[1] == '' and vim.fs.basename(vim.api.nvim_buf_get_name(0)) == 'COMMIT_EDITMSG'
	if not prefill and not preview then return end

	local original = vim.b.gitcommit_stat_rows or {}
	local block
	for i = 0, vim.api.nvim_buf_line_count(0) - 1 do
		local offset = i % chunk_size
		if offset == 0 and i > 0 then
			lines = vim.api.nvim_buf_get_lines(0, i, i + chunk_size, false)
		end
		local line = lines[offset + 1]
		line = original[line] or line
		if line == staged_heading then
			block = block or { header = i + 1, rows = {}, prefill = prefill }
		elseif block then
			if line == '#' then
				block.finish = i + 1
				break
			end
			local status, path = line:match('^#\t([^:]+):%s+(.+)$')
			if not path then return end
			block.rows[#block.rows + 1] = { text = line, status = status, path = path }
		elseif prefill and line:find('%S') and line:sub(1, 1) ~= '#' then
			prefill = false
			if not preview then return end
		end
	end
	return block
end

local function unquote_path(path)
	if path:sub(1, 1) ~= '"' then return path end
	-- Vim can decode Git's octal escapes after checking for a single quoted string.
	if path:gsub('\\.', ''):match('^"[^"]*"$') then return vim.fn.eval(path) end
end

local function find_line(lines, pattern, start)
	for i = start, #lines do
		if lines[i]:find(pattern) then return i end
	end
end

local function add_stat(block)
	local lines = vim.api.nvim_buf_get_lines(0, block.finish, -1, false)
	local first = find_line(lines, '^diff %-%-git ', 1)
	if not first then return end
	local last = find_line(lines, '^#', first + 1)
	local patch = table.concat(lines, '\n', first, last and last - 1 or #lines) .. '\n'
	local result
	local unprefixed = ('\n' .. patch):find('\ndiff %-%-git ([^\n]+) %1\n')
	for _, strip in ipairs(unprefixed and { 0, 1 } or { 1, 0 }) do
		result = vim.system({
			'git', '--no-pager', '-c', 'color.ui=false', '-c', 'core.quotePath=true',
			'apply', '--stat', '--numstat', '-p' .. strip,
		}, { stdin = patch, text = true, cwd = '/' }):wait()
		if result.code == 0 then break end
	end
	if result.code ~= 0 then return end
	local stat = vim.split(result.stdout, '\n', { trimempty = true })
	local count, tails = (#stat - 1) / 2, {}
	if count < 1 then return end
	-- Numstat supplies full paths even when the stat display truncates them.
	for i = 1, count do
		local path = stat[count + 1 + i]:match('^[^\t]+\t[^\t]+\t(.+)$')
		local tail = stat[i]:match('.* |(.-)%s*$')
		tails[path] = tail
		local decoded = unquote_path(path)
		if decoded then tails[decoded], tails[vim.json.encode(decoded)] = tail, tail end
	end
	local width = 0
	for _, row in ipairs(block.rows) do
		row.width = vim.fn.strdisplaywidth(row.text)
		width = math.max(width, row.width)
	end
	local output = { '#\tstat:       ' .. stat[count + 1]:gsub('^%s+', '') }
	local original = { [output[1]] = staged_heading }
	for _, row in ipairs(block.rows) do
		local path = row.path
		if row.status == 'renamed' or row.status == 'copied' then path = path:match('.* %-> (.+)$') or path end
		local tail = tails[path]
		local padding = string.rep(' ', width - row.width)
		output[#output + 1] = row.text .. (tail and padding .. ' |' .. tail or '')
		original[output[#output]] = row.text
	end
	vim.api.nvim_buf_set_lines(0, block.header, block.finish - 1, false, output)
	vim.b.gitcommit_stat_rows = original
end

local function title_group()
	return { paths = {}, all_new = true, all_deleted = true }
end

local function prefill_title(block)
	block = block or staged_block()
	if not block or not block.prefill then return end

	local source, tests = title_group(), title_group()
	for _, row in ipairs(block.rows) do
		local path = row.path
		if row.status == 'renamed' or row.status == 'copied' then
			local target = path:match('^.- %-> (.+)$')
			if not target or target:find(' -> ', 1, true) then return end
			path = target
		end
		path = unquote_path(path)
		if not path then return end
		local group = path:find('test', 1, true) and tests or source
		group.paths[#group.paths + 1] = path
		group.all_new = group.all_new and row.status == 'new file'
		group.all_deleted = group.all_deleted and row.status == 'deleted'
	end
	local group = #source.paths > 0 and source or tests
	local files = group.paths
	if #files == 0 then return end

	local prefix = files[1]
	if #files > 1 then prefix = vim.fs.dirname(prefix) end
	for i = 2, #files do
		while prefix ~= '.' and not vim.startswith(files[i], prefix .. '/') do
			prefix = vim.fs.dirname(prefix)
		end
	end
	if prefix == '.' then
		-- An outlying file should not hide the directory containing most changes.
		local counts = {}
		for _, file in ipairs(files) do
			local directory = vim.fs.dirname(file)
			while directory ~= '.' do
				counts[directory] = (counts[directory] or 0) + 1
				if counts[directory] > #files / 2 and (prefix == '.' or #directory > #prefix) then
					prefix = directory
				end
				directory = vim.fs.dirname(directory)
			end
		end
	end
	if prefix == '.' then
		local counts, words = {}, {}
		for _, file in ipairs(files) do
			local seen = {}
			local function add(word)
				if seen[word] then return end
				if not counts[word] then words[#words + 1] = word end
				counts[word] = (counts[word] or 0) + 1
				seen[word] = true
			end
			for component in file:gmatch('[^/]+') do
				add(component)
				-- Keep underscores within words and punctuation inside shared chunks like foo-bar.
				for first in component:gmatch('()[%w_]+') do
					local tail = component:sub(first)
					for last in tail:gmatch('[%w_]+()') do
						add(tail:sub(1, last - 1))
					end
				end
			end
		end
		for _, word in ipairs(words) do
			if counts[word] > 1 and (prefix == '.' or #word > #prefix
				or (#word == #prefix and counts[word] > counts[prefix])) then
				prefix = word
			end
		end
		if prefix == '.' then prefix = files[1] end
	end

	local description = group.all_new and 'Fiat Lux' or group.all_deleted and 'Fiat Nox' or 'Update'
	vim.api.nvim_win_set_cursor(0, { 1, 0 })
	vim.snippet.expand(prefix:gsub('[\\$}]', '\\%0') .. ': ${1:' .. description .. '}')
	vim.bo.modified = true
end

local function setup()
	require('diff').setup()
	vim.bo.expandtab = true
	vim.bo.tabstop = 4
	vim.bo.textwidth = 80
	local preview = not vim.b.gitcommit_stat_rows
	local block = staged_block(preview)
	if not block then return end
	prefill_title(block)
	if preview and block.finish then add_stat(block) end
end

return { setup = setup, prefill_title = prefill_title }
