local staged_heading = '# Changes to be committed:'
local unstaged_heading = '# Changes not staged for commit:'

local function status_blocks(preview)
	local chunk_size = 64
	local lines = vim.api.nvim_buf_get_lines(0, 0, chunk_size, false)
	local prefill = lines[1] == '' and vim.fs.basename(vim.api.nvim_buf_get_name(0)) == 'COMMIT_EDITMSG'
	if not prefill and not preview then return end

	local original = vim.b.gitcommit_stat_rows or {}
	local staged, unstaged
	for i = 0, vim.api.nvim_buf_line_count(0) - 1 do
		local offset = i % chunk_size
		if offset == 0 and i > 0 then
			lines = vim.api.nvim_buf_get_lines(0, i, i + chunk_size, false)
		end
		local line = lines[offset + 1]
		line = original[line] or line
		local block = unstaged or staged
		if line == unstaged_heading and preview then
			unstaged = { header = i + 1, rows = {} }
		elseif block and block.finish then
			break
		elseif line == staged_heading then
			staged = staged or { header = i + 1, rows = {}, prefill = prefill }
		elseif block and line == '#' then
			block.finish = i + 1
			if not preview or unstaged then break end
		elseif block then
			local status, path = line:match('^#\t([^:]+):%s+(.+)$')
			if not path then
				if unstaged then return staged end
				return
			end
			block.rows[#block.rows + 1] = { text = line, status = status, path = path }
		elseif prefill and line:find('%S') and line:sub(1, 1) ~= '#' then
			prefill = false
			if not preview then return end
		end
	end
	return staged, unstaged
end

local function unquote_path(path)
	if path:sub(1, 1) ~= '"' then return path end
	-- Vim can decode Git's octal escapes after checking for a single quoted string.
	if path:gsub('\\.', ''):match('^"[^"]*"$') then return vim.fn.eval(path) end
end

local function numstat_rows(lines)
	local first, header, staged_files
	local files, strip = 0, 1
	for i, line in ipairs(lines) do
		if line == unstaged_heading then
			staged_files = files
		elseif line:find('^diff %-%-git ') then
			first = first or i
			header = line
			files = files + 1
			if line:find('^diff %-%-git (.+) %1$') then strip = 0 end
		elseif header and (line:find('^rename from ') or line:find('^copy from ')) then
			-- For different paths, compare the header with Git's unprefixed source name.
			local source = line:match(' from (.*)$')
			if vim.startswith(header, 'diff --git ' .. source .. ' ') then strip = 0 end
		end
	end
	if not first then return end

	local patch = table.concat(lines, '\n', first) .. '\n'
	local result = vim.system({
		'git', '--no-pager', '-c', 'color.ui=false', '-c', 'core.quotePath=true',
		'apply', '--numstat', '-p' .. strip,
	}, { stdin = patch, text = true, cwd = '/' }):wait()
	if result.code ~= 0 then return end

	-- Git emits one row per diff header in patch order, even when a path appears in both sections.
	local rows = vim.split(result.stdout, '\n', { plain = true, trimempty = true })
	if #rows ~= files then return end
	if not staged_files then return rows end
	return vim.list_slice(rows, 1, staged_files), vim.list_slice(rows, staged_files + 1)
end

local function add_numstat(block, rows, original)
	local counts, additions, deletions = {}, 0, 0
	for _, line in ipairs(rows) do
		local added, deleted, path = line:match('^([%d-]+)\t([%d-]+)\t(.+)$')
		if not path then return end
		if added ~= '-' then
			additions = additions + tonumber(added)
			deletions = deletions + tonumber(deleted)
			added, deleted = '+' .. added, '-' .. deleted
		end
		counts[unquote_path(path)] = { added, deleted }
	end
	local summary = ('#\tnumstat:    %d file%s changed'):format(#rows, #rows == 1 and '' or 's')
	local summary_width = vim.fn.strdisplaywidth(summary)
	local width = summary_width
	for _, row in ipairs(block.rows) do
		row.width = vim.fn.strdisplaywidth(row.text)
		width = math.max(width, row.width)
	end
	local plus, minus = '+' .. additions, '-' .. deletions
	local format = ' | %' .. #plus .. 's %' .. #minus .. 's'
	local function render(text, size, numbers)
		if not numbers then return text end
		return text .. string.rep(' ', width - size) .. format:format(numbers[1], numbers[2])
	end
	local output = { render(summary, summary_width, { plus, minus }) }
	if original then original[output[1]] = staged_heading end
	for _, row in ipairs(block.rows) do
		local path = row.path
		if row.status == 'renamed' or row.status == 'copied' then path = path:match('.* %-> (.+)$') or path end
		output[#output + 1] = render(row.text, row.width, counts[unquote_path(path)])
		if original then original[output[#output]] = row.text end
	end
	vim.api.nvim_buf_set_lines(0, block.header, block.finish - 1, false, output)
end

local function preview_numstats(staged, unstaged)
	local last = unstaged or staged
	if not last or not last.finish then return end
	local lines = vim.api.nvim_buf_get_lines(0, last.finish, -1, false)
	local staged_rows, unstaged_rows = numstat_rows(lines)
	if not staged_rows then return end

	-- Insert the lower summary first so the staged row positions stay valid.
	if unstaged and unstaged_rows and #unstaged_rows > 0 then add_numstat(unstaged, unstaged_rows) end
	-- Only the staged rows feed the title when the config is reloaded.
	local original = {}
	if staged and #staged_rows > 0 then add_numstat(staged, staged_rows, original) end
	vim.b.gitcommit_stat_rows = original
end

local function title_files(rows)
	local source, tests = {}, {}
	for _, row in ipairs(rows) do
		local path = row.path
		if row.status == 'renamed' or row.status == 'copied' then
			local target = path:match('^.- %-> (.+)$')
			if not target or target:find(' -> ', 1, true) then return end
			path = target
		end
		path = unquote_path(path)
		if not path then return end
		local group = path:find('test', 1, true) and tests or source
		group[#group + 1] = { path = path, status = row.status }
	end
	return #source > 0 and source or tests
end

local function add_match(matches, prefix, status)
	local match = matches[prefix]
	if not match then
		match = { prefix = prefix, count = 0, status = status }
		matches[prefix] = match
	end
	match.count = match.count + 1
	if match.status ~= status then match.status = 'mixed' end
	return match
end

local function title_prefix(files)
	local first = files[1]
	if #files == 1 then return first.path, first.status end
	local prefix, status = vim.fs.dirname(first.path), first.status
	for i = 2, #files do
		while prefix ~= '.' and not vim.startswith(files[i].path, prefix .. '/') do
			prefix = vim.fs.dirname(prefix)
		end
		if prefix == '.' then break end
		if status ~= files[i].status then status = 'mixed' end
	end
	if prefix ~= '.' then return prefix, status end

	-- An outlying file should not hide the directory containing most changes.
	local directories, best = {}, nil
	for _, file in ipairs(files) do
		local directory = vim.fs.dirname(file.path)
		while directory ~= '.' do
			local match = add_match(directories, directory, file.status)
			if match.count > #files / 2 and (not best or #directory > #best.prefix) then
				best = match
			end
			directory = vim.fs.dirname(directory)
		end
	end
	if best then return best.prefix, best.status end

	local matches, words = {}, {}
	for _, file in ipairs(files) do
		local seen = {}
		local function add(word)
			if seen[word] then return end
			local match = add_match(matches, word, file.status)
			if match.count == 1 then words[#words + 1] = match end
			seen[word] = true
		end
		for component in file.path:gmatch('[^/]+') do
			add(component)
			-- Keep underscores within words and punctuation inside shared chunks like foo-bar.
			for first_index in component:gmatch('()[%w_]+') do
				local tail = component:sub(first_index)
				for last in tail:gmatch('[%w_]+()') do
					add(tail:sub(1, last - 1))
				end
			end
		end
	end
	for _, match in ipairs(words) do
		if match.count > 1 and (not best or #match.prefix > #best.prefix
			or (#match.prefix == #best.prefix and match.count > best.count)) then
			best = match
		end
	end
	if best then return best.prefix, best.status end
	return first.path, first.status
end

local descriptions = { ['new file'] = 'Fiat Lux', deleted = 'Fiat Nox' }

local function prefill_title(block)
	block = block or status_blocks()
	if not block or not block.prefill then return end

	local files = title_files(block.rows)
	if not files or #files == 0 then return end

	local prefix, status = title_prefix(files)
	local description = descriptions[status] or 'Update'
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
	local staged, unstaged = status_blocks(preview)
	if staged then prefill_title(staged) end
	if preview then preview_numstats(staged, unstaged) end
end

return { setup = setup, prefill_title = prefill_title }
