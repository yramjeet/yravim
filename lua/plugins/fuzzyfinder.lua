-- A fuzzy file finder over the current project (cwd).
--
-- Layout: the same two-float shell as the explorer — 1-line prompt on
-- top, scrolling list below — but the source is a recursive walk and
-- filtering goes through Vim's built-in fuzzy matcher.
--
-- Why duplicate the UI shell instead of sharing? With only two pickers
-- the patterns aren't clear yet; abstracting now would invent the wrong
-- interface. We extract a shared module the moment a third picker lands.

local api = vim.api
local uv  = vim.uv

local ns = api.nvim_create_namespace("yravim_fuzzyfinder")

local s = nil  -- module-level state, nil when closed

-- Cap the walk. 5000 entries is enough for almost any single repo and
-- keeps fuzzy filtering responsive on every keystroke.
local MAX_FILES = 5000

-- Directory names skipped during the walk. Mostly noise / vendored code
-- that bloats results without being useful to navigate to.
local SKIP_DIRS = {
	[".git"]         = true,
	["node_modules"] = true,
	[".venv"]        = true,
	["venv"]         = true,
	["__pycache__"]  = true,
	[".cache"]       = true,
	[".next"]        = true,
	["target"]       = true,  -- Rust / Java
	["dist"]         = true,
	["build"]        = true,
}

local M = {}

-- ── File listing ────────────────────────────────────────────────
-- Recursive walk built on libuv's sync scandir (same primitive the
-- explorer uses for one level). We collect file paths relative to
-- `root_len` so the UI shows clean relative names.
local function walk(dir, root_len, out)
	if #out >= MAX_FILES then return end
	local handle = uv.fs_scandir(dir)
	if not handle then return end
	while #out < MAX_FILES do
		local name, kind = uv.fs_scandir_next(handle)
		if not name then break end
		if not SKIP_DIRS[name] then
			local full = dir .. "/" .. name
			if kind == "directory" then
				walk(full, root_len, out)
			elseif kind == "file" then
				-- +2 strips the root path AND the leading "/" after it.
				out[#out + 1] = full:sub(root_len + 2)
			end
		end
	end
end

local function list_project(root)
	local out = {}
	walk(root, #root, out)
	return out
end

-- ── Fuzzy filtering ─────────────────────────────────────────────
-- Vim's matchfuzzypos returns a 3-element list:
--   [1] = matched strings, ranked by score
--   [2] = matched character positions (per match, 0-indexed into the string)
--   [3] = scores
-- We only need the first two. Empty query short-circuits to the full
-- list with no positions (so render() skips the per-char highlight pass).
local function fuzzy(files, query)
	if query == "" then return files, nil end
	local res = vim.fn.matchfuzzypos(files, query)
	return res[1], res[2]
end

-- ── Rendering ───────────────────────────────────────────────────
local function render()
	if not s or not api.nvim_buf_is_valid(s.list_buf) then return end

	local lines = {}
	for i, f in ipairs(s.filtered) do
		lines[i] = "  " .. f
	end
	if #lines == 0 then lines = { "  (no matches)" } end

	api.nvim_buf_set_lines(s.list_buf, 0, -1, false, lines)
	api.nvim_buf_clear_namespace(s.list_buf, ns, 0, -1)

	-- Per-character match highlight. Each `pos` is 0-indexed into the
	-- ORIGINAL filename, so we add +2 to skip the "  " indent we prepend.
	-- Drawn before the row highlight so the selection bg lays on top
	-- without occluding the match color (fg-only highlights compose fine).
	if s.match_pos then
		for i, pos in ipairs(s.match_pos) do
			if i > #s.filtered then break end
			for _, p in ipairs(pos) do
				api.nvim_buf_set_extmark(s.list_buf, ns, i - 1, p + 2, {
					end_col  = p + 3,
					hl_group = "YravimFuzzyMatch",
				})
			end
		end
	end

	-- Selected-row highlight. line_hl_group sets the bg for the whole row.
	if s.cursor <= #s.filtered then
		api.nvim_buf_set_extmark(s.list_buf, ns, s.cursor - 1, 0, {
			line_hl_group = "PmenuSel",
		})
	end

	-- The list window has no keyboard focus, but its cursor controls
	-- scroll position — moving it keeps the selection visible.
	if api.nvim_win_is_valid(s.list_win) and s.cursor <= #s.filtered then
		api.nvim_win_set_cursor(s.list_win, { s.cursor, 0 })
	end
end

local function refresh()
	if not s then return end
	local q = api.nvim_buf_get_lines(s.prompt_buf, 0, 1, false)[1] or ""
	s.filtered, s.match_pos = fuzzy(s.all_files, q)
	s.cursor = 1
	render()
end

local function move(delta)
	if not s or #s.filtered == 0 then return end
	s.cursor = math.max(1, math.min(#s.filtered, s.cursor + delta))
	render()
end

-- ── Closing ─────────────────────────────────────────────────────
function M.close()
	if not s then return end
	-- Leave insert mode before tearing down. Without this, the editor
	-- stays in the insert mode that startinsert put us in for the prompt,
	-- and the file we open inherits it.
	vim.cmd("stopinsert")
	for _, win in ipairs({ s.list_win, s.prompt_win }) do
		if win and api.nvim_win_is_valid(win) then
			api.nvim_win_close(win, true)
		end
	end
	for _, buf in ipairs({ s.list_buf, s.prompt_buf }) do
		if buf and api.nvim_buf_is_valid(buf) then
			api.nvim_buf_delete(buf, { force = true })
		end
	end
	s = nil
end

-- ── Open the selected file ──────────────────────────────────────
local function open_selected(cmd)
	if not s then return end
	local pick = s.filtered[s.cursor]
	if not pick then return end

	local path = s.root .. "/" .. pick
	local src_win = s.src_win
	M.close()
	if api.nvim_win_is_valid(src_win) then
		api.nvim_set_current_win(src_win)
	end
	vim.cmd((cmd or "edit") .. " " .. vim.fn.fnameescape(path))
end

-- ── Opening the picker ──────────────────────────────────────────
function M.open()
	if s then M.close(); return end

	local W = math.floor(vim.o.columns * 0.7)
	local H = math.floor(vim.o.lines   * 0.6)
	local R = math.floor((vim.o.lines   - H) / 2)
	local C = math.floor((vim.o.columns - W) / 2)

	s = {
		src_win = api.nvim_get_current_win(),
		root    = vim.fn.getcwd(),
		cursor  = 1,
	}
	s.all_files = list_project(s.root)
	s.filtered  = s.all_files
	s.match_pos = nil

	-- Title shows project root + file count so you know what scope you're
	-- searching. `:~` collapses $HOME to ~ for readability.
	local title = string.format(
		" %s  (%d files) ",
		vim.fn.fnamemodify(s.root, ":~"),
		#s.all_files
	)

	s.prompt_buf = api.nvim_create_buf(false, true)
	s.prompt_win = api.nvim_open_win(s.prompt_buf, true, {
		relative  = "editor",
		row       = R, col = C,
		width     = W, height = 1,
		border    = "rounded",
		title     = title,
		title_pos = "center",
		style     = "minimal",
	})

	s.list_buf = api.nvim_create_buf(false, true)
	s.list_win = api.nvim_open_win(s.list_buf, false, {
		relative = "editor",
		row      = R + 3, col = C,
		width    = W, height = H,
		border   = "rounded",
		style    = "minimal",
	})

	render()

	local opts = { buffer = s.prompt_buf, nowait = true, silent = true }
	local both = { "i", "n" }
	vim.keymap.set(both, "<Esc>",  M.close,                                opts)
	vim.keymap.set("n",  "q",      M.close,                                opts)
	-- <CR> replaces the current buffer; <S-CR> opens in a vertical split
	-- so picks land alongside. <C-x>/<C-v> are explicit split forms.
	vim.keymap.set(both, "<CR>",    function() open_selected("edit")   end, opts)
	vim.keymap.set(both, "<S-CR>",  function() open_selected("vsplit") end, opts)
	vim.keymap.set(both, "<C-x>",   function() open_selected("split")  end, opts)
	vim.keymap.set(both, "<C-v>",   function() open_selected("vsplit") end, opts)
	vim.keymap.set(both, "<C-j>",  function() move(1)                 end, opts)
	vim.keymap.set(both, "<C-k>",  function() move(-1)                end, opts)
	vim.keymap.set(both, "<Down>", function() move(1)                 end, opts)
	vim.keymap.set(both, "<Up>",   function() move(-1)                end, opts)

	api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, {
		buffer   = s.prompt_buf,
		callback = refresh,
	})

	vim.cmd("startinsert")
end

return M
