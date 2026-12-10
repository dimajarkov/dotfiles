-- Set <space> as leader (must happen before other plugins loaded)
vim.g.mapleader = ' '
vim.g.maplocalleader = ' '

-- Detect files changed by external coding agents while Nvim is idle.
vim.o.autoread = true
vim.o.updatetime = 500

vim.api.nvim_create_autocmd({ 'FocusGained', 'BufEnter', 'CursorHold' }, {
	group = vim.api.nvim_create_augroup('auto-read-files', { clear = true }),
	desc = 'Reload buffers changed outside Neovim',
	callback = function()
		vim.cmd('checktime')
	end,
})

-- Recover if a terminal pane's working directory was removed or is unreadable before Nvim starts.
-- Oil's filetype fallback needs a readable cwd when it opens an unresolved path.
local uv = vim.uv or vim.loop
local function is_readable_dir(path)
	if not path or vim.fn.isdirectory(path) ~= 1 then
		return false
	end

	return uv.fs_scandir(path) ~= nil
end

local function fallback_dir()
	local home = vim.env.HOME
	return is_readable_dir(home) and home or nil
end

local function is_unreadable_dir(path)
	return path ~= nil and vim.fn.isdirectory(path) == 1 and not is_readable_dir(path)
end

local function ensure_valid_cwd()
	local cwd = uv.cwd()
	if is_readable_dir(cwd) then
		return true
	end

	local fallback = fallback_dir()
	if fallback then
		vim.cmd.cd(fallback)
	end

	return is_readable_dir(uv.cwd())
end

-- Redirect explicit Oil directory URLs when a mounted volume is not readable.
-- This runs before Oil's own BufReadCmd handler and prevents an avoidable render error.
vim.api.nvim_create_autocmd('BufReadCmd', {
	group = vim.api.nvim_create_augroup('oil-cwd-recovery', { clear = true }),
	pattern = 'oil://*',
	nested = true,
	callback = function(args)
		local bufname = vim.api.nvim_buf_get_name(args.buf)
		local path = bufname:match('^oil://(.*)$')
		local fallback = fallback_dir()
		if path and vim.endswith(path, '/') and is_unreadable_dir(path) and fallback then
			-- Oil may already have a buffer for the fallback directory. Its helper
			-- handles both renaming and replacing the current buffer without E95.
			require('oil.util').rename_buffer(args.buf, 'oil://' .. fallback .. '/')
			vim.notify_once(
				'Cannot read ' .. path .. '; Oil opened your home directory instead',
				vim.log.levels.WARN
			)
		end
	end,
})

local function open_oil()
	if ensure_valid_cwd() then
		vim.cmd('Oil')
	end
end

ensure_valid_cwd()
vim.api.nvim_create_autocmd({ 'BufEnter', 'FocusGained' }, {
	group = vim.api.nvim_create_augroup('cwd-recovery', { clear = true }),
	desc = 'Recover from a removed working directory',
	callback = function() ensure_valid_cwd() end,
})

-- Relative line numbers
vim.o.relativenumber = true
vim.o.number = true -- display absolute line number instead of 0

-- Case-insensitive searching unless we use capital letters
vim.o.ignorecase = true
vim.o.smartcase = true

-- Sync vim and system clipboards
vim.schedule(function()
	local is_ssh = vim.env.SSH_TTY or vim.env.SSH_CONNECTION

	if is_ssh then
		vim.g.clipboard = "osc52"
		vim.opt.clipboard = ""
	else
		vim.g.clipboard = nil
		vim.opt.clipboard = "unnamedplus"
	end
end)

-- Copy to clipboard shortcuts
vim.keymap.set('n', '<leader>cp', function()
	local path = vim.fn.expand('%:p')
	vim.fn.setreg('+', path)
	vim.notify('Copied: ' .. path)
end, { desc = 'Copy absolute path' })

vim.keymap.set('n', '<leader>cr', function()
	local path = vim.fn.expand('%')
	vim.fn.setreg('+', path)
	vim.notify('Copied: ' .. path)
end, { desc = 'Copy relative path' })

-- Raise dialog if you close unsaved buffer (prevent mistakes)
vim.o.confirm = true

-- Disable swap files to prevent annoying errors
vim.opt.swapfile = false

-- Snappy escape
vim.o.ttimeoutlen = 1

-- Match macOS Option-Delete behavior while editing text or commands
vim.keymap.set({ 'i', 'c' }, '<M-BS>', '<C-W>', { desc = 'Delete previous word' })

-- Vim diagnostics
vim.diagnostic.config({
	underline = false,       -- don't underline errors
	severity_sort = true,    -- show most severe error first
	update_in_insert = false, -- don't update while typing
	float = { source = 'if_many' }, -- nicer look for floats and show source if multiple sources (ex. ruff and ty)
	jump = { float = true }, -- automatically open the diagnostic float if you jump with [d ]d
})

-- Show diagnostics
vim.keymap.set('n', '<leader>D', vim.diagnostic.open_float, { desc = 'Show diagnostics' })

-- Easily move between windows
vim.keymap.set('n', '<C-h>', '<C-w><C-h>', { desc = 'Move focus to the left window' })
vim.keymap.set('n', '<C-l>', '<C-w><C-l>', { desc = 'Move focus to the right window' })
vim.keymap.set('n', '<C-j>', '<C-w><C-j>', { desc = 'Move focus to the lower window' })
vim.keymap.set('n', '<C-k>', '<C-w><C-k>', { desc = 'Move focus to the upper window' })

-- Better command line movements
vim.keymap.set("c", "<C-b>", "<Left>")
vim.keymap.set("c", "<C-f>", "<Right>")
vim.keymap.set("c", "<C-a>", "<Home>")
vim.keymap.set("c", "<C-e>", "<End>")
vim.keymap.set("c", "<M-b>", "<S-Left>")
vim.keymap.set("c", "<M-f>", "<S-Right>")

-- Highlight yanks
vim.api.nvim_create_autocmd('TextYankPost', {
	group = vim.api.nvim_create_augroup('highlight-yank', { clear = true }),
	callback = function() vim.highlight.on_yank({ timeout = 300 }) end,
})

-- Plugins
-- Pack guide: https://echasnovski.com/blog/2026-03-13-a-guide-to-vim-pack#update
vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1
vim.pack.add({
	'https://github.com/ibhagwan/fzf-lua',
	'https://github.com/nvim-treesitter/nvim-treesitter', -- also $ brew install tree-sitter-cli
	'https://github.com/neovim/nvim-lspconfig',
	'https://github.com/karb94/neoscroll.nvim',
	'https://github.com/mfussenegger/nvim-dap',
	'https://github.com/stevearc/oil.nvim',
	'https://github.com/esmuellert/codediff.nvim',
	'https://github.com/goolord/alpha-nvim',
	'https://github.com/nvim-mini/mini.nvim',
	'https://github.com/folke/which-key.nvim',
	'https://github.com/nvim-lua/plenary.nvim',
	'https://github.com/kdheepak/lazygit.nvim',
	{ src = 'https://github.com/saghen/blink.cmp', version = vim.version.range('1.x') }, -- pinning so rust binary dependency automatically downloads
	-- Colorschemes
	'https://github.com/projekt0n/github-nvim-theme',
	'https://github.com/rebelot/kanagawa.nvim',
	{ src = "https://github.com/rose-pine/neovim", name = "rose-pine" },
	'https://github.com/vague-theme/vague.nvim',
	'https://github.com/vossenwout/guts.nvim',
})

-- Mini.nvim
require('mini.ai').setup()
require('mini.diff').setup()
require('mini.icons').setup()

-- Keybinding guide
require('which-key').setup({
	preset = 'modern',
	spec = {
		{ '<leader>c', group = 'clipboard' },
		{ '<leader>d', group = 'debug / diagnostics / diff' },
		{ '<leader>f', group = 'find' },
		{ '<leader>g', group = 'git' },
		{ '<leader>r', group = 'review' },
	},
})

-- GitHub Colorscheme
require('github-theme').setup({
	options = {
		hide_end_of_buffer = true,
		terminal_colors = true,
		transparent = false,
	},
})
-- Kanagawa Colorscheme
require('kanagawa').setup({
	colors = {
		theme = {
			all = {
				ui = {
					bg_gutter = "none"
				}
			}
		}
	}
})
-- Keep GitHub Dark Default in dark mode and GitHub Light Default in light mode.
require("rose-pine").setup()
require('system-appearance').setup()
require('tabline').setup()
require('statusline').setup()

-- Markdown
local function open_with_glow()
	local path = vim.api.nvim_buf_get_name(0)
	if path == '' then
		vim.notify('Save this buffer before opening Glow', vim.log.levels.WARN)
		return
	end
	if vim.bo.modified then
		vim.notify('Save changes before opening Glow', vim.log.levels.WARN)
		return
	end
	if vim.fn.executable('glow') ~= 1 then
		vim.notify('Glow is not installed or is not on PATH', vim.log.levels.ERROR)
		return
	end

	local source = vim.api.nvim_get_current_buf()
	local window = vim.api.nvim_get_current_win()
	local view = vim.fn.winsaveview()
	local preview = vim.api.nvim_create_buf(false, true)
	local function close_preview()
		if vim.api.nvim_get_current_buf() == preview then
			vim.cmd.stopinsert()
		end
		if vim.api.nvim_win_is_valid(window) and vim.api.nvim_win_get_buf(window) == preview
			and vim.api.nvim_buf_is_valid(source) then
			vim.api.nvim_win_set_buf(window, source)
			vim.api.nvim_win_call(window, function() vim.fn.winrestview(view) end)
		end
		if vim.api.nvim_buf_is_valid(preview) then
			vim.api.nvim_buf_delete(preview, { force = true })
		end
	end

	vim.api.nvim_win_set_buf(window, preview)
	vim.bo[preview].bufhidden = 'wipe'
	-- :! uses pipes, causing Glow to replace the theme with its plain "notty" style.
	-- Give the reader a real terminal and keep the user's style/width settings.
	local job = vim.fn.jobstart({ 'glow', '--tui', path }, {
		term = true,
		-- Glow 2.x treats even --pager=false as a request for an external pager.
		-- Glow's legacy high-performance viewport uses scroll-region writes
		-- that can leave short documents blank in an embedded terminal.
		env = { GLOW_PAGER = 'false', GLOW_HIGH_PERFORMANCE_PAGER = 'false' },
		on_exit = function(_, code)
			vim.schedule(function()
				close_preview()
				if code ~= 0 then
					vim.notify('Glow exited with code ' .. code, vim.log.levels.ERROR)
				end
			end)
		end,
	})
	if job <= 0 then
		close_preview()
		vim.notify('Could not start Glow', vim.log.levels.ERROR)
		return
	end
	-- Glow does not request mouse input, so Neovim otherwise scrolls the
	-- terminal view instead of the document. Send the reader's scroll keys.
	for key, input in pairs({ ScrollWheelDown = 'j', ScrollWheelUp = 'k' }) do
		vim.keymap.set({ 't', 'n' }, '<' .. key .. '>', function()
			vim.api.nvim_chan_send(job, input)
		end, { buffer = preview, desc = 'Scroll Glow document' })
	end
	require('glow-references').attach(preview, source)
	vim.cmd.startinsert()
end

vim.api.nvim_create_user_command('Glow', open_with_glow, { desc = 'Read current file with Glow' })
vim.keymap.set('n', '<leader>mp', open_with_glow, { desc = 'Read Markdown with Glow' })

-- FzfLua Setup
local fzf = require('fzf-lua')
fzf.setup({
	fzf_colors = false,
	grep = {
		rg_opts = table.concat({
			"--column --line-number --no-heading --color=always --smart-case --max-columns=4096",
			"--colors 'path:none'",
			"--colors 'line:none'",
			"--colors 'column:none'",
			"--colors 'match:fg:225,255,229'",
			"-e",
		}, " "),
	},
	ui_select = true,
	keymap = {
		builtin = {
			["<C-d>"] = 'preview-page-down', -- Better scrolling within the displays
			["<C-u>"] = 'preview-page-up',
		},
	},
	winopts = {
		height  = 0.95, -- window height
		width   = 0.90, -- window width
		preview = {
			layout   = 'vertical',
			vertical = "down:30%",
		}
	},
	files = {
		formatter = 'path.filename_first',
	},
})

vim.keymap.set('n', '<leader><leader>', '<cmd>FzfLua files<cr>', { desc = 'Find files' })
vim.keymap.set('n', '<leader>/', '<cmd>FzfLua live_grep<cr>', { desc = 'Find live grep' })
vim.keymap.set('n', '<leader>fr', '<cmd>FzfLua resume<cr>', { desc = 'Resume last picker' })
vim.keymap.set('n', '<leader>,', '<cmd>FzfLua buffers<cr>', { desc = 'Buffers' })

vim.keymap.set('n', 'grr', fzf.lsp_references, { desc = 'References' })
vim.keymap.set('n', 'gri', fzf.lsp_implementations, { desc = 'Implementations' })
vim.keymap.set('n', 'gra', fzf.lsp_code_actions, { desc = 'Code actions' })
vim.keymap.set('n', 'gd', fzf.lsp_definitions, { desc = 'Go to definition' })

vim.keymap.set('n', '<leader>fc', '<cmd>FzfLua colorschemes<cr>', { desc = 'Pick colorscheme' })

-- Treesitter
-- The plugin ships queries but not compiled parsers, so install the languages we
-- use and keep them in Neovim's managed data directory.
local treesitter_languages = {
	'bash',
	'css',
	'html',
	'javascript',
	'json',
	'lua',
	'markdown',
	'python',
	'query',
	'tsx',
	'typescript',
	'vim',
	'vimdoc',
	'yaml',
}
local treesitter = require('nvim-treesitter')
treesitter.setup({
	install_dir = vim.fn.stdpath('data') .. '/site',
})

local treesitter_filetypes = {
	'bash',
	'css',
	'html',
	'javascript',
	'javascriptreact',
	'json',
	'lua',
	'markdown',
	'python',
	'query',
	'tsx',
	'typescript',
	'typescriptreact',
	'vim',
	'vimdoc',
	'yaml',
}
local function start_treesitter(buf)
	if vim.api.nvim_buf_is_valid(buf) then
		pcall(vim.treesitter.start, buf)
	end
end

vim.cmd('syntax off') -- Make it obvious if treesitter is missing
vim.api.nvim_create_autocmd('FileType', {
	pattern = treesitter_filetypes,
	callback = function(args) start_treesitter(args.buf) end,
})

-- Refresh already-open buffers after a first-run parser installation finishes.
local treesitter_install = treesitter.install(treesitter_languages)
treesitter_install:await(function(err)
	if err then return end
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.tbl_contains(treesitter_filetypes, vim.bo[buf].filetype) then
			start_treesitter(buf)
		end
	end
end)

-- LSP
vim.lsp.enable({
	'ty',            -- also $ uv tool install ty@latest
	'ruff',          -- also $ uv tool install ruff@latest
	'lua_ls'         -- also $ brew install lua-language-server
})
vim.o.signcolumn = 'yes' -- make lsp warnings not widen the gutter
-- Auto-format ("lint") on save (adapted from neovim docs :help auto-format)
vim.api.nvim_create_autocmd('LspAttach', {
	group = vim.api.nvim_create_augroup('my.lsp', { clear = true }),
	callback = function(ev)
		local client = assert(vim.lsp.get_client_by_id(ev.data.client_id))
		if not client:supports_method('textDocument/willSaveWaitUntil')
		    and client:supports_method('textDocument/formatting') then
			vim.api.nvim_create_autocmd('BufWritePre', {
				group = vim.api.nvim_create_augroup('my.lsp.fmt', { clear = false }),
				buffer = ev.buf,
				callback = function()
					vim.lsp.buf.format({ bufnr = ev.buf, id = client.id, timeout_ms = 1000 })
				end,
			})
		end
	end,
})
-- Blink.cmp
require('blink.cmp').setup({
	signature = {
		enabled = true,
		window = { show_documentation = false },
	},
})

-- Neoscroll
require('neoscroll').setup({
	hide_cursor = false,
	stop_eof = true,
	easing = 'quadratic',
	duration_multiplier = 0.30,
})

-- Dap (debugging)
local dap = require('dap')
dap.adapters.debugpy = function(cb, config) -- also $ uv tool install debugpy@latest
	if config.request == 'attach' then
		cb({
			type = 'server',
			port = config.connect.port,
			host = config.connect.host or '127.0.0.1',
		})
	else
		cb({
			type = 'executable',
			command = 'debugpy-adapter',
		})
	end
end
dap.configurations.python = { -- https://github.com/microsoft/debugpy/wiki/Debug-configuration-settings
	{
		type = 'debugpy',
		request = 'launch',
		name = 'Launch file',
		program = '${file}',
		justMyCode = false,
		python = function()
			local root = vim.fs.root(0, '.venv')
			return { root and root .. '/.venv/bin/python' or 'python3' }
		end,
		cwd = function()
			return vim.fs.root(0, '.venv') or vim.fn.getcwd()
		end,
	},
	{
		type = 'debugpy',
		request = 'launch',
		name = 'Pytest current file',
		module = 'pytest',
		args = { '${file}', '-s' },
		justMyCode = false,
		python = function()
			local root = vim.fs.root(0, '.venv')
			return { root and root .. '/.venv/bin/python' or 'python3' }
		end,
		cwd = function()
			return vim.fs.root(0, '.venv') or vim.fn.getcwd()
		end,
	},
	{
		type = 'debugpy',
		request = 'launch',
		name = 'Pytest current file -k',
		module = 'pytest',
		args = function()
			local test_name = vim.fn.input('pytest -k: ')
			return { '${file}', '-s', '-k', test_name }
		end,
		justMyCode = false,
		python = function()
			local root = vim.fs.root(0, '.venv')
			return { root and root .. '/.venv/bin/python' or 'python3' }
		end,
		cwd = function()
			return vim.fs.root(0, '.venv') or vim.fn.getcwd()
		end,
	},
}
vim.keymap.set('n', '<leader>db', dap.toggle_breakpoint, { desc = 'Debug toggle breakpoint' })
vim.keymap.set('n', '<leader>dc', dap.continue, { desc = 'Debug continue' })
vim.keymap.set('n', '<leader>dq', dap.terminate, { desc = 'Debug terminate' })
vim.keymap.set('n', '<leader>dr', dap.repl.open, { desc = 'Debug open REPL' })
vim.keymap.set('n', '<leader>dl', dap.run_last, { desc = 'Debug run last' })
vim.keymap.set({ 'n', 'v' }, '<leader>dk', require('dap.ui.widgets').hover, { desc = 'Debug hover' })
vim.keymap.set('n', '<Down>', dap.step_over, { desc = 'Debug step over' })
vim.keymap.set('n', '<Right>', dap.step_into, { desc = 'Debug step into' })
vim.keymap.set('n', '<Left>', dap.step_out, { desc = 'Debug step out' })
vim.keymap.set('n', '<Up>', dap.restart_frame, { desc = 'Debug restart frame' })

-- Oil.nvim
local function select_oil_entry()
	local oil = require("oil")
	local entry = oil.get_cursor_entry()
	local dir = oil.get_current_dir()

	if entry and entry.type == "file" and dir and vim.endswith(entry.name:lower(), ".pdf") then
		vim.ui.open(dir .. entry.name)
		return
	end

	require("oil.actions").select.callback()
end

require("oil").setup({
	keymaps = {
		["<CR>"] = { callback = select_oil_entry, desc = "Open PDFs externally" },
		["<C-h>"] = "<C-w>h",
		["<BS>"] = "<C-w>h", -- only if your terminal sends Ctrl-h as BS
		["<C-l>"] = "<C-w>l",
		["<C-j>"] = "<C-w>j",
		["<C-k>"] = "<C-w>k",
		["Y"] = {
			function()
				local oil = require("oil")
				local entry = oil.get_cursor_entry()
				local dir = oil.get_current_dir()

				if not entry or not dir then
					return
				end

				local path = dir .. entry.name
				vim.fn.setreg("+", path)
				vim.fn.setreg("\"", path)
				vim.notify("Copied " .. path)
			end,
			desc = "Copy full path",
		},
	},
	columns = {
		{ "mtime", highlight = "Comment" },
		"icon",
	},
	view_options = {
		show_hidden = true,
		sort = {
			{ "type",  "asc" },
			{ "mtime", "desc" },
		}
	},
})
vim.keymap.set("n", "-", open_oil, { desc = "Open parent directory" })

local function git_line_history(start_line, end_line)
	start_line, end_line = math.min(start_line, end_line), math.max(start_line, end_line)
	local range = start_line .. ',' .. end_line .. ':' .. vim.fn.expand('%:t')
	local command = { 'git', '-C', vim.fn.expand('%:p:h'), '--no-pager', 'log', '-L', range }
	local output = vim.fn.systemlist(command)
	local command_text = vim.fn.join(vim.tbl_map(vim.fn.shellescape, command), ' ')

	vim.cmd('vnew')
	vim.bo.buftype = 'nofile'
	vim.bo.filetype = 'diff'
	vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.list_extend({ command_text, '' }, output))
	vim.bo.modified = false
end

vim.keymap.set('n', '<leader>gg', function()
	vim.cmd('tabnew | terminal lazygit')
	vim.cmd.startinsert()
end, { desc = 'Open LazyGit in a tab' })
vim.keymap.set('n', '<leader>gb', function() vim.ui.open(vim.fn.systemlist('git remote get-url origin')[1]) end,
	{ desc = 'Open git remote' })
vim.keymap.set('n', '<leader>gl', function()
	git_line_history(vim.fn.line('.'), vim.fn.line('.'))
end, { desc = 'Git line history' })
vim.keymap.set('v', '<leader>gl', function()
	git_line_history(vim.fn.line('v'), vim.fn.line('.'))
end, { desc = 'Git line history' })

-- CodeDiff review
require('codediff').setup({
	explorer = {
		width = 50,
		view_mode = 'tree',
		auto_open_on_cursor = true,
		line_stats = { enabled = true },
	},
	diff = {
		compact = true,
		compact_context_lines = 8,
		compact_sync_folds = true,
	},
})
vim.keymap.set('n', '<leader>dv', '<cmd>CodeDiff<cr>', { desc = 'Toggle CodeDiff review' })
vim.keymap.set('n', '<leader>dh', '<cmd>CodeDiff history %<cr>', { desc = 'CodeDiff file history' })
vim.keymap.set('n', '<leader>dH', '<cmd>CodeDiff history<cr>', { desc = 'CodeDiff repository history' })
vim.keymap.set('n', '<leader>rm', '<cmd>CodeDiff main<cr>', { desc = 'Compare working tree to main' })
vim.keymap.set('n', '<leader>rh', '<cmd>CodeDiff HEAD~1<cr>', { desc = 'Compare working tree to HEAD~1' })

-- Compatibility shortcuts from the previous local setup.
vim.keymap.set('n', '<leader>o', open_oil, { desc = 'Open file browser' })
vim.keymap.set('n', '<leader>f', '<cmd>FzfLua files<cr>', { desc = 'Find files' })
vim.keymap.set('n', '<leader>b', '<cmd>FzfLua buffers<cr>', { desc = 'Buffers' })
vim.keymap.set('n', '<leader>d', vim.diagnostic.open_float, { desc = 'Show diagnostics' })

-- Home-row horizontal movement from the previous local setup.
vim.keymap.set({ 'n', 'v' }, 'l', 'h', {})
vim.keymap.set({ 'n', 'v' }, ';', 'l', {})

-- Start screen
local alpha = require('alpha')
local dashboard = require('alpha.themes.dashboard')
dashboard.section.header.val = vim.split(
	[[
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠠⣴⢋⣔⣶⣿⢋⣙⣳⣤⣀⣠⣤⠐⠄⠀⠄⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠰⣿⡾⣿⣿⣿⣿⣿⣿⣿⣬⣥⣤⣠⡦⠖⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠠⣿⣿⣿⣿⣿⣿⣿⣿⡟⠛⠆⢀⠀⠇⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢀⣤⣤⣄⣠⣤⣄⠄⡀⢠⣯⣿⣿⣿⣿⣿⣿⣾⣷⣤⢔⣊⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢠⣾⣿⣿⣿⣿⣿⣿⣿⣾⣽⣧⣿⣿⣿⣿⣿⣿⣿⣿⣿⣾⣭⡟⠊⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠁⠀⠀⢀⣤⣾⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡗⠀⠻⢿⣿⣉⠛⢻⣿⠉⠀⠀⢸⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠸⠀⠀⣼⢯⣿⣿⣿⣿⣿⣿⣿⣿⣻⣿⣿⣿⢿⣿⣷⠠⢠⢏⣿⠉⠉⠩⠛⡄⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⢀⠄⠀⠓⣶⣯⣿⣿⣿⣿⣟⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣇⣇⣚⡁⠀⠁⢠⠀⠇⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠈⠃⡀⠀⣿⣿⣿⣿⣿⣟⣿⣯⣷⣻⣽⣿⣯⣟⢻⣻⣿⣿⣿⣷⢶⠞⢗⣲⣄⡤⡂⠉⠀⠂⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠉⣹⠛⠏⢳⡀⠹⣿⣿⣿⣿⣿⣿⣿⣯⣤⣝⣿⣿⣿⣿⣿⣶⣷⣟⠃⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⣾⣦⡿⠋⣗⠤⢹⡜⢛⠻⣿⣿⣷⣾⣿⣯⣧⡽⣿⣿⣿⣿⣷⣍⢳⢥⡄⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⡗⠍⣅⣴⣿⣄⡘⠆⠈⠨⡌⢻⣿⡗⣬⣼⢟⣫⡾⢿⣿⣿⣿⣿⡿⡄⢮⣆⠀⠂⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⢠⠦⢀⡀⠀⠀⠀⢇⢸⡭⠓⠁⠁⠜⠈⠄⠀⠱⡀⢻⣿⣾⡤⢼⣿⣖⣿⣿⣿⣿⣿⣷⡆⠀⠈⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⢀⣔⣋⣥⢋⢹⡀⠀⠀⢰⢸⢀⢴⣀⣤⠦⠀⠨⠃⠀⠒⢮⣿⣵⣧⣸⣿⣿⣿⣿⣿⣿⣿⣿⣷⣄⠀⠀⠀⠀⠀⡄⠄⠀⠀⠀⠀⠀⠀⠀
⠀⣀⡆⡎⡀⠀⠀⠀⠀⠀⠀⠰⠀⠸⠀⠷⣶⣆⣶⡆⠀⠀⣀⣿⡿⢸⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡀⠀⠀⠀⣰⠆⢀⡀⠆⠀⠀⠀⠀
⠀⢕⣿⢀⣱⠪⢧⢻⠇⢀⠀⠀⠀⠀⠀⠀⠙⠯⡄⣙⣧⢤⣷⠿⣿⣼⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣄⠀⠀⠛⣴⣵⡿⣣⢨⠄⠀⠀
⢰⡆⡜⡎⠁⠀⢰⠒⣾⢠⡄⠀⠀⠀⠀⠀⠀⠀⠸⢿⣿⠿⠁⠀⢸⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣷⢦⣗⣈⢻⣄⡟⠅⣀⢠⡄
⠀⢿⠀⠐⢠⣆⠲⡶⡗⠱⡇⠀⠀⠀⠀⠀⠀⠀⠀⠈⠀⠀⠀⢠⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣧⠩⣽⣿⣿⡳⣿⢴⡿⠅
⢰⢘⠀⢻⡄⢧⠸⣗⡧⢄⣾⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢀⣾⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣷⢠⣟⣾⡇⢹⠓⠀⠀
⠈⡈⡀⠀⠁⡈⠚⣿⣉⣓⠏⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⡴⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣯⠾⠃⣯⠀⡀⠀
⠀⢳⣤⡀⠀⢰⠀⠻⣿⡿⠀⠀⠀⠀⠀⠀⠀⢀⠀⢠⠎⣰⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣧⣳⠆⢱⡇⠘⣄
⠀⠈⠿⠹⠆⢀⡆⠈⠁⡇⠀⠀⠀⠀⠀⠀⡞⠃⣿⡏⢠⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⠻⢠⠀⡇⡀⢚
⠀⠀⠀⣼⠀⠸⠅⠀⠀⢺⠀⠀⠀⠀⠀⣼⡷⢋⣼⢷⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣇⢾⣧⢰⠃⢠
⠀⠀⢀⠫⠀⣆⠀⠀⠀⢚⠄⠀⠀⠀⠀⠛⣠⠋⢸⣾⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡏⣻⡆⠘⠄⠈
⠀⠀⢀⡀⠇⠀⠀⡀⠀⣿⡸⣤⣤⣀⠀⢸⣧⣠⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣧⣻⣇⢠⠀⡀
⠀⠀⣸⡇⢠⠀⠀⢠⠃⠘⣽⣿⣿⣿⣶⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡗⢙⣮⠂⠀⠀
⠀⢰⣿⣿⣈⠀⠀⠠⠷⣠⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡇⠲⠄⢃⠀⠀
⠀⠘⣿⣿⣿⡄⠀⠀⣸⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣇⠁⠀⠀⠀⠀
⠀⠀⣿⣿⣿⣧⣰⣾⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡿⢂⠂⡀⠀⠀⠀
        ]], '\n', { trimempty = true })
dashboard.section.header.opts.hl = 'Comment'
dashboard.section.buttons.val = {}
dashboard.section.footer.val = "Do it poorly, that's easy!"
dashboard.section.footer.opts.hl = 'Comment'
alpha.setup(dashboard.opts)
