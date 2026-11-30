-- `nvim <url>`, `:edit <url>` and `:GhOpen [url]` open a GitHub file permalink
-- (…/blob/<ref>/<path>#L10-L20) in a read-only scratch buffer, with the cursor
-- on the first linked line and the linked lines highlighted. `:GhOpen` without
-- an argument reads the URL from the clipboard. The file is fetched with `gh`,
-- so private repositories work and no local clone is needed. Other http(s) URLs
-- keep Neovim's built-in handling.

local namespace = vim.api.nvim_create_namespace 'gh-open'

local function fail(msg)
	vim.notify('GhOpen: ' .. msg, vim.log.levels.ERROR)
end

local function parse(url)
	local location, fragment = unpack(vim.split(vim.trim(url), '#', { plain = true }))
	local owner, repo, rest = location:gsub('%?.*$', ''):match '^https://github%.com/([^/]+)/([^/]+)/blob/(.+)$'
	if not owner then
		return nil
	end
	fragment = fragment or ''
	local first = tonumber(fragment:match '^L(%d+)')
	local last = tonumber(fragment:match '%-L(%d+)') or first
	return { owner = owner, repo = repo, parts = vim.split(rest, '/', { plain = true }), first = first, last = last }
end

-- A branch name may contain slashes, so the URL does not say where the ref ends:
-- try each split, shortest ref first.
local function fetch(link)
	local err = 'no file path in URL'
	for i = 1, #link.parts - 1 do
		local ref = table.concat(link.parts, '/', 1, i)
		local path = table.concat(link.parts, '/', i + 1)
		local out = vim.system({
			'gh',
			'api',
			'-H',
			'Accept: application/vnd.github.raw+json',
			('repos/%s/%s/contents/%s?ref=%s'):format(link.owner, link.repo, path, ref),
		}, { text = true }):wait(15000)
		if out.code == 0 then
			return out.stdout, ref, vim.uri_decode(path)
		end
		err = vim.trim(out.stderr or '')
	end
	return nil, err
end

local function load(buf, link)
	vim.bo[buf].buftype = 'nofile'
	vim.bo[buf].swapfile = false
	local content, ref, path = fetch(link)
	if not content then
		return fail(ref)
	end
	vim.bo[buf].modifiable = true
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split((content:gsub('\n$', '')), '\n', { plain = true }))
	vim.bo[buf].modified = false
	vim.bo[buf].modifiable = false
	vim.bo[buf].filetype = vim.filetype.match { buf = buf, filename = path } or ''
	if not link.first then
		return
	end
	local count = vim.api.nvim_buf_line_count(buf)
	local first = math.max(1, math.min(link.first, count))
	vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
	for line = first, math.min(link.last, count) do
		vim.api.nvim_buf_set_extmark(buf, namespace, line - 1, 0, { line_hl_group = 'Visual' })
	end
	-- `:edit` places the cursor after BufReadCmd returns.
	vim.schedule(function()
		for _, win in ipairs(vim.fn.win_findbuf(buf)) do
			vim.api.nvim_win_set_cursor(win, { first, 0 })
			vim.api.nvim_win_call(win, function()
				vim.cmd 'normal! zz'
			end)
		end
	end)
end

-- Every matching BufReadCmd runs, so the built-in handler cannot stay registered
-- next to this one: it is loaded now (its guard makes the later load a no-op)
-- and replaced by a dispatcher that falls back to it.
vim.cmd.runtime 'plugin/net.lua'
local builtin = vim.api.nvim_get_autocmds { group = 'nvim.net.remotefile', event = 'BufReadCmd' }
for _, autocmd in ipairs(builtin) do
	vim.api.nvim_del_autocmd(autocmd.id)
end

vim.api.nvim_create_autocmd('BufReadCmd', {
	group = vim.api.nvim_create_augroup('gh-open', { clear = true }),
	pattern = { 'http://*', 'https://*' },
	-- FileType must fire for highlighting and LSP setup.
	nested = true,
	desc = 'Open GitHub file permalinks',
	callback = function(ev)
		local link = parse(ev.file)
		if link then
			return load(ev.buf, link)
		end
		for _, autocmd in ipairs(builtin) do
			autocmd.callback(ev)
		end
	end,
})

vim.api.nvim_create_user_command('GhOpen', function(cmd)
	local url = vim.trim(cmd.args ~= '' and cmd.args or vim.fn.getreg '+')
	if not parse(url) then
		return fail('not a GitHub file URL: ' .. url)
	end
	vim.cmd('edit ' .. vim.fn.fnameescape(url))
end, {
	nargs = '?',
	desc = 'Open a GitHub file permalink',
})
