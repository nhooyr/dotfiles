local snippets = {
	global = {
		FX = 'Fiat Lux$0',
		fx = 'Fiat Lux$0',
		FN = 'Fiat Nox$0',
		fn = 'Fiat Nox$0',
		chat = 'chat: ${1:Improvements}$0',
		todo = 'TODO: ${1:desc}$0',

		fmt = 'format$0',
		Fmt = 'Format$0',
		fmts = 'formatting$0',
		Fmts = 'Formatting$0',
		imp = 'improve$0',
		Imp = 'Improve$0',
		imps = 'improvements$0',
		Imps = 'Improvements$0',
		garg = 'gargantuan$0',
		Garg = 'Gargantuan$0',
		up = 'update$0',
		Up = 'Update$0',
		ups = 'updates$0',
		Ups = 'Updates$0',
		sim = 'simplify$0',
		Sim = 'Simplify$0',
		sims = 'simplifications$0',
		Sims = 'Simplifications$0',

		play = 'hello world: ${1:One} ${2:Two} ${3:Three} $1$0',
	},
	go = {
		ife = 'if err != nil {\n\t${1:return err}\n}\n$0',
	},
	markdown = {
		['#t'] = function() return '## ' .. os.date('%B %-d, %Y') end,
	},
}

local function available_snippets()
	return vim.tbl_extend('force', snippets.global, snippets[vim.bo.filetype] or {})
end

local function match_trigger(before)
	-- Include leading punctuation only when it belongs to a snippet trigger.
	local prefix = before:match('[^%w_%s][%w_]*$')
	if prefix then
		for trigger in pairs(available_snippets()) do
			if vim.startswith(trigger, prefix) then return prefix end
		end
	end
	return before:match('[%w_]*$')
end

local function resolve(body)
	if type(body) == 'function' then return body() end
	return body
end

-- Jumping or stopping can leave the cursor at the same byte as a pending expansion.
local pending
local function stop_snippet()
	pending = nil
	vim.snippet.stop()
end

local function jump_snippet(direction)
	pending = nil
	if vim.snippet.active({ direction = direction }) then
		vim.snippet.jump(direction)
	end
end

local function expand_at(pos, length, body)
	vim.api.nvim_buf_set_text(pos.buf, pos.row, pos.col - length, pos.row, pos.col, {})
	vim.snippet.expand(body)
end

local function match_lsp_snippet(result, pos, before, encoding)
	local defaults = result.itemDefaults or {}
	local word_start = vim.fn.match(before, [[\k*$]])
	for _, item in ipairs(result.items or result) do
		if (item.insertTextFormat or defaults.insertTextFormat) == vim.lsp.protocol.InsertTextFormat.Snippet then
			local edit = item.textEdit
			local range = edit and (edit.range or edit.insert) or defaults.editRange
			range = range and (range.insert or range)
			local start = word_start
			if range then
				if range.start.line ~= pos.row or vim.pos.lsp(pos.buf, range['end'], encoding) ~= pos then
					goto continue
				end
				start = vim.pos.lsp(pos.buf, range.start, encoding).col
			end
			local text = before:sub(start + 1)
			if text ~= '' and (text == item.label or text == item.filterText) then
				local body = edit and edit.newText or item.textEditText or item.insertText or item.label
				if body ~= '' then return body, #text, item.additionalTextEdits end
			end
		end
		::continue::
	end
end

local function expand_lsp_snippet(pos, before)
	local request = {}
	pending = request
	local win = vim.api.nvim_get_current_win()
	local tick = vim.api.nvim_buf_get_changedtick(pos.buf)
	local method = 'textDocument/completion'
	for _, client in ipairs(vim.lsp.get_clients({ bufnr = pos.buf, method = method })) do
		local encoding = client.offset_encoding
		client:request(method, {
			textDocument = vim.lsp.util.make_text_document_params(pos.buf),
			position = pos:to_lsp(encoding),
			context = { triggerKind = vim.lsp.protocol.CompletionTriggerKind.Invoked },
		}, function(err, result)
			if pending ~= request or err or type(result) ~= 'table'
				or vim.fn.mode() ~= 'i' or vim.fn.pumvisible() == 1
				or vim.api.nvim_get_current_win() ~= win or vim.api.nvim_get_current_buf() ~= pos.buf
				or vim.api.nvim_buf_get_changedtick(pos.buf) ~= tick or vim.pos.cursor(win) ~= pos then return end
			local body, length, edits = match_lsp_snippet(result, pos, before, encoding)
			if not body then return end
			pending = nil
			if edits then vim.lsp.util.apply_text_edits(edits, pos.buf, encoding, nil, { keep_cursor = true }) end
			expand_at(vim.pos.cursor(win), length, body)
		end, pos.buf)
	end
end

local function expand_snippet()
	local pos = vim.pos.cursor()
	local before = vim.api.nvim_get_current_line():sub(1, pos.col)
	local trigger = match_trigger(before)
	local body = (snippets[vim.bo.filetype] or {})[trigger] or snippets.global[trigger]
	if body then
		expand_at(pos, #trigger, resolve(body))
	elseif before:find('%S') then
		expand_lsp_snippet(pos, before)
	end
end

local function complete(findstart, base)
	if findstart == 1 then
		local before = vim.fn.getline('.'):sub(1, vim.fn.col('.') - 1)
		return #before - #match_trigger(before)
	end
	local matches = {}
	for trigger, body in pairs(available_snippets()) do
		if vim.startswith(trigger, base) then
			local info = ' ' .. resolve(body):gsub('\n', '\n ')
			matches[#matches + 1] = { word = trigger, menu = '[snippets.lua]', info = info, user_data = 'snip', dup = 1 }
		end
	end
	table.sort(matches, function(a, b) return a.word < b.word end)
	return matches
end

local function completion_selected()
	local item = vim.fn.complete_info({ 'completed' }).completed
	if not item then return false end
	return item.user_data == 'snip'
		or vim.tbl_get(item, 'user_data', 'nvim', 'lsp', 'completion_item', 'insertTextFormat')
		== vim.lsp.protocol.InsertTextFormat.Snippet
end

vim.api.nvim_create_autocmd('CompleteDone', {
	group = vim.api.nvim_create_augroup('snippets', { clear = true }),
	callback = function()
		if vim.v.event.reason == 'accept' and vim.v.completed_item.user_data == 'snip' then
			require('snippets').expand()
		end
	end,
})

return {
	expand = expand_snippet,
	stop = stop_snippet,
	jump = jump_snippet,
	complete = complete,
	completion_selected = completion_selected,
}
