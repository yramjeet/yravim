-- A minimal floating-window file explorer.
--
-- Layout: two stacked floats — a 1-line prompt on top, a scrolling list
-- below. The prompt holds keyboard focus; the list is for display only,
-- with selection driven by extmarks (so the cursor stays in the prompt).
--
-- Source: a flat `ls` of the current path. Directories descend on <CR>;
-- files open. `../` walks up. No recursion, no .gitignore magic — the
-- listing is exactly what's at the path.

local api = vim.api
local uv  = vim.uv  -- libuv bindings, gives us fs_scandir for sync dir reads

-- Stable namespace for our extmarks. Same id every call, so we can
-- clear-and-redraw on each render without disturbing other plugins' marks.
local ns = api.nvim_create_namespace("yravim_explorer")

-- Module-level state. `nil` when the picker is closed. Stored at module
-- scope so keymaps and autocmds installed on the prompt buffer can read
-- and mutate the same handles.
local s = nil

local M = {}

-- ── Path listing ────────────────────────────────────────────────
-- Read a single directory level. Returns a list of entries with directories
-- first (sorted, trailing `/`), then files (sorted). `../` is prepended so
-- the user can walk up — except at filesystem root, where there's nothing
-- above. No recursion: the listing is *only* what's at `path`.
local function list_path(path)
	local items = {}
	if path ~= "/" then items[#items + 1] = "../" end

	local handle = uv.fs_scandir(path)
	if not handle then return items end

	local dirs, files = {}, {}
	while true do
		local name, kind = uv.fs_scandir_next(handle)
		if not name then break end
		if kind == "directory" then
			dirs[#dirs + 1] = name .. "/"
		else
			files[#files + 1] = name
		end
	end
	table.sort(dirs)
	table.sort(files)
	for _, d in ipairs(dirs)  do items[#items + 1] = d end
	for _, f in ipairs(files) do items[#items + 1] = f end
	return items
end

-- ── Filtering ───────────────────────────────────────────────────
-- Plain case-insensitive substring match on the typed query. Filters the
-- current path's entries — typing doesn't recurse into subdirs.
local function filter(entries, query)
	if query == "" then return entries end
	local q = query:lower()
	local out = {}
	for _, e in ipairs(entries) do
		if e:lower():find(q, 1, true) then
			out[#out + 1] = e
		end
	end
	return out
end

-- ── Window title ────────────────────────────────────────────────
-- Show the current path in the prompt's border title. We re-pass the
-- full window config because nvim_win_set_config requires positional
-- options together — partial title-only updates aren't supported.
local function set_title()
	if not (s and api.nvim_win_is_valid(s.prompt_win)) then return end
	local g = s.geom
	api.nvim_win_set_config(s.prompt_win, {
		relative  = "editor",
		row       = g.R, col = g.C,
		width     = g.W, height = 1,
		border    = "rounded",
		title     = " " .. vim.fn.fnamemodify(s.path, ":~") .. " ",
		title_pos = "center",
	})
end

-- ── Rendering ───────────────────────────────────────────────────
local function render()
	if not s or not api.nvim_buf_is_valid(s.list_buf) then return end

	local lines = {}
	for i, e in ipairs(s.filtered) do
		lines[i] = "  " .. e
	end
	if #lines == 0 then lines = { "  (empty)" } end

	api.nvim_buf_set_lines(s.list_buf, 0, -1, false, lines)
	api.nvim_buf_clear_namespace(s.list_buf, ns, 0, -1)

	-- Highlight the selected row using our theme's PmenuSel color so the
	-- picker visually matches completion popups.
	if s.cursor <= #s.filtered then
		api.nvim_buf_set_extmark(s.list_buf, ns, s.cursor - 1, 0, {
			line_hl_group = "PmenuSel",
		})
	end

	-- The list window doesn't have keyboard focus, but its cursor still
	-- controls scroll position. Move it to the selection so off-screen
	-- entries scroll into view.
	if api.nvim_win_is_valid(s.list_win) and s.cursor <= #s.filtered then
		api.nvim_win_set_cursor(s.list_win, { s.cursor, 0 })
	end
end

-- Re-filter against the current prompt text and redraw.
local function refresh()
	if not s then return end
	local q = api.nvim_buf_get_lines(s.prompt_buf, 0, 1, false)[1] or ""
	s.filtered = filter(s.entries, q)
	s.cursor = 1
	render()
end

-- Move the selection within the filtered list, clamped to its bounds.
local function move(delta)
	if not s or #s.filtered == 0 then return end
	s.cursor = math.max(1, math.min(#s.filtered, s.cursor + delta))
	render()
end

-- Replace the prompt buffer's content. Used after descent/ascent to
-- clear the previous query so the new listing shows in full.
local function clear_prompt()
	api.nvim_buf_set_lines(s.prompt_buf, 0, -1, false, { "" })
end

-- Reload entries from `s.path` and reset the picker UI.
local function reload()
	s.entries  = list_path(s.path)
	s.filtered = s.entries
	s.cursor   = 1
	clear_prompt()
	set_title()
	render()
end

-- ── Closing ─────────────────────────────────────────────────────
function M.close()
	if not s then return end
	-- Leave insert mode before tearing down. Without this, the editor
	-- stays in the insert mode that startinsert put us in for the prompt,
	-- and the file we open inherits it.
	vim.cmd("stopinsert")
	-- Close windows first, then wipe buffers. Order matters: closing a
	-- buffer that's still displayed in a window can leave a stale window.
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

-- ── Selection handler ───────────────────────────────────────────
-- `<CR>` and split keys all flow through here. Behavior depends on the
-- selected entry:
--   `../`        → walk up one level
--   `something/` → descend into that subdir
--   plain file   → open with `cmd` ("edit", "split", "vsplit")
local function select_entry(cmd)
	if not s then return end
	local pick = s.filtered[s.cursor]
	if not pick then return end

	if pick == "../" then
		s.path = vim.fs.dirname(s.path)
		reload()
		return
	end

	local full = (s.path == "/" and "" or s.path) .. "/" .. pick
	if pick:sub(-1) == "/" then
		-- Strip trailing slash before storing — vim.fs.dirname expects no slash.
		s.path = full:sub(1, -2)
		reload()
		return
	end

	-- File: close the picker and open in the source window.
	local src_win = s.src_win
	M.close()
	if api.nvim_win_is_valid(src_win) then
		api.nvim_set_current_win(src_win)
	end
	vim.cmd((cmd or "edit") .. " " .. vim.fn.fnameescape(full))
end

-- ── Opening the picker ──────────────────────────────────────────
function M.open()
	-- Toggle: a second invocation closes an open picker instead of stacking.
	if s then M.close(); return end

	-- Geometry: 70% × 60% of the editor, centered. Stored on state so
	-- set_title() can re-pass it when the path changes.
	local W = math.floor(vim.o.columns * 0.7)
	local H = math.floor(vim.o.lines   * 0.6)
	local R = math.floor((vim.o.lines   - H) / 2)
	local C = math.floor((vim.o.columns - W) / 2)

	s = {
		src_win = api.nvim_get_current_win(),
		path    = vim.fn.getcwd(),
		cursor  = 1,
		geom    = { W = W, H = H, R = R, C = C },
	}
	s.entries  = list_path(s.path)
	s.filtered = s.entries

	-- Prompt buffer: 1-row floating window with rounded border and a
	-- title slot we'll keep in sync with the current path.
	-- `style = "minimal"` strips line numbers/sign column so the single
	-- character of input isn't dwarfed by chrome.
	s.prompt_buf = api.nvim_create_buf(false, true)
	s.prompt_win = api.nvim_open_win(s.prompt_buf, true, {
		relative  = "editor",
		row       = R, col = C,
		width     = W, height = 1,
		border    = "rounded",
		title     = " " .. vim.fn.fnamemodify(s.path, ":~") .. " ",
		title_pos = "center",
		style     = "minimal",
	})

	-- List window: anchored 3 rows below the prompt's top edge. The +3
	-- accounts for the prompt's content row plus its top + bottom border.
	s.list_buf = api.nvim_create_buf(false, true)
	s.list_win = api.nvim_open_win(s.list_buf, false, {
		relative = "editor",
		row      = R + 3, col = C,
		width    = W, height = H,
		border   = "rounded",
		style    = "minimal",
	})

	render()

	-- Keymaps live on the prompt buffer so they vanish with it. `nowait`
	-- stops Neovim from delaying these by `timeoutlen` to check for
	-- multi-key sequences — picker keys should feel instant.
	local opts = { buffer = s.prompt_buf, nowait = true, silent = true }
	local both = { "i", "n" }
	vim.keymap.set(both, "<Esc>",  M.close,                                opts)
	vim.keymap.set("n",  "q",      M.close,                                opts)
	-- <CR> replaces the current buffer; <S-CR> opens in a vertical split
	-- so picks land alongside. <C-x>/<C-v> are explicit split forms.
	-- (Directories descend regardless of cmd.)
	vim.keymap.set(both, "<CR>",    function() select_entry("edit")    end, opts)
	vim.keymap.set(both, "<S-CR>",  function() select_entry("vsplit")  end, opts)
	vim.keymap.set(both, "<C-x>",   function() select_entry("split")   end, opts)
	vim.keymap.set(both, "<C-v>",   function() select_entry("vsplit")  end, opts)
	vim.keymap.set(both, "<C-j>",  function() move(1)                 end, opts)
	vim.keymap.set(both, "<C-k>",  function() move(-1)                end, opts)
	vim.keymap.set(both, "<Down>", function() move(1)                 end, opts)
	vim.keymap.set(both, "<Up>",   function() move(-1)                end, opts)

	-- Re-filter on every prompt edit. Both events because users edit in
	-- insert (TextChangedI) and might also delete in normal mode.
	api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, {
		buffer   = s.prompt_buf,
		callback = refresh,
	})

	-- Insert mode by default so typing immediately filters.
	vim.cmd("startinsert")
end

return M
