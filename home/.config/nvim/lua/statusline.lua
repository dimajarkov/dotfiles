local M = {}
local api, fn = vim.api, vim.fn
local width = fn.strdisplaywidth
local left_cap, right_cap = '', ''

local modes = {
	n = { label = 'NORMAL', group = 'Normal' },
	no = { label = 'O-PEND', group = 'Normal' },
	nov = { label = 'O-PEND', group = 'Normal' },
	noV = { label = 'O-PEND', group = 'Normal' },
	['no\22'] = { label = 'O-PEND', group = 'Normal' },
	niI = { label = 'NORMAL', group = 'Normal' },
	niR = { label = 'NORMAL', group = 'Normal' },
	niV = { label = 'NORMAL', group = 'Normal' },
	nt = { label = 'NORMAL', group = 'Normal' },
	i = { label = 'INSERT', group = 'Insert' },
	ic = { label = 'INSERT', group = 'Insert' },
	ix = { label = 'INSERT', group = 'Insert' },
	v = { label = 'VISUAL', group = 'Visual' },
	V = { label = 'V-LINE', group = 'Visual' },
	['\22'] = { label = 'V-BLOCK', group = 'Visual' },
	s = { label = 'SELECT', group = 'Visual' },
	S = { label = 'S-LINE', group = 'Visual' },
	['\19'] = { label = 'S-BLOCK', group = 'Visual' },
	R = { label = 'REPLACE', group = 'Replace' },
	Rc = { label = 'REPLACE', group = 'Replace' },
	Rx = { label = 'REPLACE', group = 'Replace' },
	Rv = { label = 'V-REPLACE', group = 'Replace' },
	c = { label = 'COMMAND', group = 'Command' },
	cv = { label = 'COMMAND', group = 'Command' },
	ce = { label = 'COMMAND', group = 'Command' },
	r = { label = 'PROMPT', group = 'Command' },
	rm = { label = 'MORE', group = 'Command' },
	['r?'] = { label = 'CONFIRM', group = 'Command' },
	['!'] = { label = 'SHELL', group = 'Terminal' },
	t = { label = 'TERMINAL', group = 'Terminal' },
}

local git_cache = {}
local git_inflight = {}
local icon_hl_cache = {}
local surface_bg = 0x21262d

local function hl_colors(name)
	local hl = api.nvim_get_hl(0, { name = name, link = false, create = false })
	if hl.reverse then return hl.bg, hl.fg end
	return hl.fg, hl.bg
end

local function escape(text)
	return (text:gsub('%%', '%%%%'))
end

local function clip(text, limit, keep_end)
	if limit <= 0 then return '' end
	if width(text) <= limit then return text end
	local ellipsis = '…'
	local budget = limit - width(ellipsis)
	if budget <= 0 then return ellipsis end
	local count = fn.strchars(text, true)
	local low, high = 0, math.min(count, budget)
	while low < high do
		local middle = math.floor((low + high + 1) / 2)
		local part = fn.strcharpart(text, keep_end and count - middle or 0, middle, true)
		if width(part) <= budget then low = middle else high = middle - 1 end
	end
	local part = fn.strcharpart(text, keep_end and count - low or 0, low, true)
	return keep_end and (ellipsis .. part) or (part .. ellipsis)
end

local function highlights()
	local light = vim.o.background == 'light'
	local normal_fg, normal_bg = hl_colors('Normal')
	local canvas_bg = normal_bg or (light and 0xffffff or 0x0d1117)
	local text_fg = normal_fg or (light and 0x1f2328 or 0xe6edf3)
	local muted_fg = hl_colors('Comment') or (light and 0x57606a or 0x8b949e)

	local is_github = vim.g.colors_name and vim.g.colors_name:match('^github_')
	local _, tab_bg = hl_colors('TabLine')
	if not is_github and tab_bg and tab_bg ~= canvas_bg then
		surface_bg = tab_bg
	else
		surface_bg = light and 0xeaeef2 or 0x21262d
	end

	local err_fg = hl_colors('DiagnosticError') or (light and 0xd1242f or 0xf85149)
	local warn_fg = hl_colors('DiagnosticWarn') or (light and 0x9a6700 or 0xd29922)
	local mod_fg = light and 0x9a6700 or 0xe3b341

	-- Keep the bar itself invisible against the editor canvas so only pills stand out.
	api.nvim_set_hl(0, 'StatusLine', { fg = text_fg, bg = canvas_bg })
	api.nvim_set_hl(0, 'StatusLineNC', { fg = muted_fg, bg = canvas_bg })
	api.nvim_set_hl(0, 'DotfilesStatusFill', { fg = muted_fg, bg = canvas_bg })

	api.nvim_set_hl(0, 'DotfilesStatusPill', { fg = text_fg, bg = surface_bg })
	api.nvim_set_hl(0, 'DotfilesStatusPillMuted', { fg = muted_fg, bg = surface_bg })
	api.nvim_set_hl(0, 'DotfilesStatusPillEdge', { fg = surface_bg, bg = canvas_bg })
	api.nvim_set_hl(0, 'DotfilesStatusModified', { fg = mod_fg, bg = surface_bg, bold = true })
	api.nvim_set_hl(0, 'DotfilesStatusError', { fg = err_fg, bg = surface_bg })
	api.nvim_set_hl(0, 'DotfilesStatusWarn', { fg = warn_fg, bg = surface_bg })

	local mode_fg = light and 0xffffff or 0x0d1117
	local mode_bgs = light and {
		Normal = 0x0969da,
		Insert = 0x1a7f37,
		Visual = 0x8250df,
		Replace = 0xcf222e,
		Command = 0xbf8700,
		Terminal = 0x1b7c83,
	} or {
		Normal = 0x79c0ff,
		Insert = 0x3fb950,
		Visual = 0xd2a8ff,
		Replace = 0xff7b72,
		Command = 0xe3b341,
		Terminal = 0x56d4dd,
	}
	for name, bg in pairs(mode_bgs) do
		api.nvim_set_hl(0, 'DotfilesStatusMode' .. name, { fg = mode_fg, bg = bg, bold = true })
		api.nvim_set_hl(0, 'DotfilesStatusMode' .. name .. 'Edge', { fg = bg, bg = canvas_bg })
	end

	icon_hl_cache = {}
end

local function pill_icon_hl(source_hl)
	if not source_hl or source_hl == '' then return 'DotfilesStatusPill' end
	local cached = icon_hl_cache[source_hl]
	if cached then return cached end
	local name = 'DotfilesStatusIcon_' .. source_hl:gsub('[^%w_]', '_')
	local fg = hl_colors(source_hl)
	if fg then
		api.nvim_set_hl(0, name, { fg = fg, bg = surface_bg })
	else
		api.nvim_set_hl(0, name, { link = 'DotfilesStatusPill' })
	end
	icon_hl_cache[source_hl] = name
	return name
end

local function wrap_pill(body, body_hl, edge_hl)
	return '%#' .. edge_hl .. '#' .. left_cap
		.. '%#' .. body_hl .. '# ' .. body .. ' '
		.. '%#' .. edge_hl .. '#' .. right_cap
		.. '%#DotfilesStatusFill#'
end

local function surface_pill(body)
	return wrap_pill(body, 'DotfilesStatusPill', 'DotfilesStatusPillEdge')
end

local function get_icon(category, name)
	if _G.MiniIcons then
		local ok, icon, hl = pcall(_G.MiniIcons.get, category, name)
		if ok and icon then return icon, hl end
	end
	if category == 'directory' then return '󰉋', nil end
	return '', nil
end

local function current_dir_for_git(buf)
	local bo = vim.bo[buf]
	local name = api.nvim_buf_get_name(buf)
	if bo.filetype == 'oil' then
		local ok, oil = pcall(require, 'oil')
		local dir = ok and oil.get_current_dir(buf) or name:gsub('^oil://', '')
		if dir and dir ~= '' then return dir end
	elseif bo.buftype == '' and name ~= '' then
		return fn.fnamemodify(name, ':p:h')
	end
	return fn.getcwd()
end

local function refresh_git_branch(dir)
	if not dir or dir == '' or git_inflight[dir] then return end
	if fn.isdirectory(dir) ~= 1 then return end
	git_inflight[dir] = true
	pcall(vim.system, { 'git', '-C', dir, 'rev-parse', '--abbrev-ref', 'HEAD' }, { text = true, timeout = 1000 }, function(res)
		vim.schedule(function()
			git_inflight[dir] = nil
			local branch = ''
			if res.code == 0 and res.stdout then
				branch = vim.trim(res.stdout)
				if branch == 'HEAD' then
					branch = 'detached'
				end
			end
			if git_cache[dir] ~= branch then
				git_cache[dir] = branch
				vim.cmd('redrawstatus')
			end
		end)
	end)
end

local function oil_item_count(buf)
	local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
	local count = 0
	for _, line in ipairs(lines) do
		if line ~= '' and not line:match('%s%.%./$') and line ~= '../' then
			count = count + 1
		end
	end
	return count
end

local function path_pill(buf, max_pill_width)
	local bo = vim.bo[buf]
	local name = api.nvim_buf_get_name(buf)
	local icon, icon_hl, label, keep_end = '', nil, '', false

	if bo.filetype == 'oil' then
		local ok, oil = pcall(require, 'oil')
		local dir = ok and oil.get_current_dir(buf) or name:gsub('^oil://', '')
		label = fn.fnamemodify(dir or '', ':~')
		if label == '' then label = '~/' end
		icon, icon_hl = get_icon('directory', label)
		keep_end = true
	elseif bo.buftype == 'terminal' then
		icon = ''
		local tail = name:match('term://.-//%d+:(.*)$')
		if tail and tail:find('glow', 1, true) then
			label = 'Glow'
		elseif tail and tail ~= '' then
			label = fn.fnamemodify(tail:match('^%S+') or tail, ':t')
		else
			label = 'Terminal'
		end
	elseif name == '' then
		label = '[No Name]'
	else
		local tail = fn.fnamemodify(name, ':t')
		icon, icon_hl = get_icon('file', tail)
		label = fn.fnamemodify(name, ':~:.')
		keep_end = true
	end

	local icon_w = icon ~= '' and (width(icon) + 1) or 0
	local mod_w = bo.modified and 2 or 0
	local ro_w = (bo.buftype == '' and (bo.readonly or not bo.modifiable)) and 2 or 0
	local overhead = 4 + icon_w + mod_w + ro_w
	local label_budget = math.max(1, max_pill_width - overhead)

	label = fn.strtrans(label)
	local clipped = clip(label, label_budget, keep_end)

	local parts = {}
	if icon ~= '' then
		local hl = pill_icon_hl(icon_hl)
		table.insert(parts, '%#' .. hl .. '#' .. escape(icon) .. '%#DotfilesStatusPill# ')
	end
	table.insert(parts, escape(clipped))

	if bo.modified then
		table.insert(parts, ' %#DotfilesStatusModified#●%#DotfilesStatusPill#')
	end
	if ro_w > 0 then
		table.insert(parts, ' %#DotfilesStatusPillMuted#%#DotfilesStatusPill#')
	end

	return surface_pill(table.concat(parts)), overhead + width(clipped)
end

local function diagnostics_pill(buf)
	local bo = vim.bo[buf]
	if bo.filetype == 'oil' or bo.buftype ~= '' then return nil, 0 end
	local counts = vim.diagnostic.count(buf)
	local errors = counts[vim.diagnostic.severity.ERROR] or 0
	local warns = counts[vim.diagnostic.severity.WARN] or 0
	if errors == 0 and warns == 0 then return nil, 0 end

	local parts = {}
	local plain = {}
	if errors > 0 then
		local s = ' ' .. errors
		table.insert(parts, '%#DotfilesStatusError#' .. s .. '%#DotfilesStatusPill#')
		table.insert(plain, s)
	end
	if warns > 0 then
		local s = ' ' .. warns
		table.insert(parts, '%#DotfilesStatusWarn#' .. s .. '%#DotfilesStatusPill#')
		table.insert(plain, s)
	end
	local text = table.concat(plain, ' ')
	return surface_pill(table.concat(parts, ' ')), width(text) + 4
end

local function location_pill(buf)
	local bo = vim.bo[buf]
	local text
	if bo.filetype == 'oil' then
		local n = oil_item_count(buf)
		text = n == 1 and '1 item' or (n .. ' items')
	elseif bo.buftype == 'terminal' then
		text = 'term'
	else
		local pos = api.nvim_win_get_cursor(0)
		text = pos[1] .. ':' .. (pos[2] + 1)
	end
	return surface_pill('%#DotfilesStatusPillMuted#' .. escape(text) .. '%#DotfilesStatusPill#'), width(text) + 4
end

function M.render()
	local buf = api.nvim_get_current_buf()
	if vim.bo[buf].filetype == 'alpha' then
		return '%#DotfilesStatusFill#'
	end

	local total_width = vim.o.columns
	local mode_info = modes[fn.mode(1)] or modes[fn.mode()] or { label = 'NORMAL', group = 'Normal' }
	local mode_hl = 'DotfilesStatusMode' .. mode_info.group
	local mode_str = wrap_pill(mode_info.label, mode_hl, mode_hl .. 'Edge')
	local mode_w = width(mode_info.label) + 4

	local right_pills = {}
	local right_w = 0

	local diag_str, diag_w = diagnostics_pill(buf)
	local loc_str, loc_w = location_pill(buf)

	local dir = current_dir_for_git(buf)
	local branch = git_cache[dir]
	if branch == nil then
		refresh_git_branch(dir)
		branch = ''
	end
	local branch_str, branch_w = nil, 0
	if branch ~= '' then
		local clipped_branch = clip(branch, 24, false)
		local plain = ' ' .. clipped_branch
		branch_str = surface_pill('%#DotfilesStatusPillMuted# %#DotfilesStatusPill#' .. escape(clipped_branch))
		branch_w = width(plain) + 4
	end

	-- Reserve outer margins (2) + mode pill + gaps (2) + minimum path pill width (18).
	local available_right = total_width - mode_w - 22
	if loc_str and loc_w <= available_right then
		table.insert(right_pills, loc_str)
		right_w = right_w + loc_w
	end
	if diag_str and right_w + 1 + diag_w <= available_right then
		table.insert(right_pills, 1, diag_str)
		right_w = right_w + 1 + diag_w
	end
	if branch_str and right_w + 1 + branch_w <= available_right then
		table.insert(right_pills, 1, branch_str)
		right_w = right_w + 1 + branch_w
	end

	-- Compute exact remaining budget for the path pill so the bar never overflows.
	-- Layout: ' ' (1) + mode (mode_w) + ' ' (1) + path (path_w) + ' ' (1) + right (right_w) + ' ' (1 if right > 0)
	local right_total = right_w > 0 and (right_w + 2) or 1
	local max_path_pill_w = math.max(10, total_width - 2 - mode_w - right_total)
	local path_str = path_pill(buf, max_path_pill_w)

	local left = ' ' .. mode_str .. ' ' .. path_str
	local right = #right_pills > 0 and (table.concat(right_pills, ' ') .. ' ') or ''
	return '%#DotfilesStatusFill#' .. left .. '%=' .. right
end

function M.setup()
	highlights()
	local group = api.nvim_create_augroup('dotfiles-statusline', { clear = true })
	api.nvim_create_autocmd('ColorScheme', {
		group = group,
		callback = highlights,
	})
	api.nvim_create_autocmd({ 'BufEnter', 'DirChanged', 'FocusGained', 'TermClose' }, {
		group = group,
		callback = function(args)
			refresh_git_branch(current_dir_for_git(args.buf))
		end,
	})
	api.nvim_create_autocmd('DiagnosticChanged', {
		group = group,
		callback = function() vim.cmd('redrawstatus') end,
	})

	vim.o.laststatus = 3
	vim.o.showmode = false
	vim.o.statusline = "%!v:lua.require('statusline').render()"
end

return M
