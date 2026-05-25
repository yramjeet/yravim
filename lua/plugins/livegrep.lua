-- A text search across the current project (cwd).
--
-- Layout: same two-float shell as explorer/fuzzyfinder.
-- Source: shells out to ripgrep (rg) per <CR>, falling back to BSD grep
-- when rg isn't installed. Search is async (vim.system) so the editor
-- stays responsive on big projects, but only fires on <CR> — not on
-- every keystroke. Type the query, press Enter, navigate, Enter again
-- on a result to open it.

local api = vim.api

local ns = api.nvim_create_namespace("yravim_livegrep")
local s = nil  -- module-level state, nil when closed

-- Hard cap on results. Beyond this the picker is unusable anyway.
local MAX_RESULTS = 1000

-- Common noise dirs to exclude from search. Matches the fuzzyfinder
-- skip list — same intent (don't surface vendored / generated code).
local SKIP_DIRS = { ".git", "node_modules", ".venv", "__pycache__", "build", "dist", ".cache", ".next", "target" }

local M = {}

-- ── Backend selection ───────────────────────────────────────────
-- rg is preferred (faster, smarter case, column info). grep is the
-- fallback so the plugin works on any macOS without extra installs.
local function backend()
	if vim.fn.executable("rg") == 1 then return "rg" end
	return "grep"
end

-- Build the argv for whichever backend is in use. We pass `--` before
-- the query to defang any leading-dash queries (otherwise `-x` would
-- look like a flag).
local function build_cmd(tool, query, root)
	if tool == "rg" then
		return {
			"rg", "--vimgrep", "--smart-case",
			"--max-count=50",     -- per-file cap so one huge file can't dominate
			"--max-columns=200",  -- truncate very long lines server-side
			"--color=never",
			"--", query, root,
		}
	end
	-- BSD grep on macOS: -r recursive, -I skip binary files, -n line
	-- numbers, -i case-insensitive. No column info; we'll synth col=1.
	local cmd = { "grep", "-rIn", "-i" }
	for _, d in ipairs(SKIP_DIRS) do
		cmd[#cmd + 1] = "--exclude-dir=" .. d
	end
	cmd[#cmd + 1] = "--"
	cmd[#cmd + 1] = query
	cmd[#cmd + 1] = root
	return cmd
end

-- Parse the backend's stdout into our result tuples.
-- rg --vimgrep:  path:line:col:text
-- grep -rIn:     path:line:text
local function parse_output(tool, stdout, root)
	local out = {}
	for line in (stdout or ""):gmatch("[^\n]+") do
		local path, lnum, col, text
		if tool == "rg" then
			path, lnum, col, text = line:match("^([^:]+):(%d+):(%d+):(.*)$")
		else
			path, lnum, text = line:match("^([^:]+):(%d+):(.*)$")
			col = 1
		end
		if path then
			-- Strip the absolute root prefix so display stays readable.
			path = path:gsub("^" .. vim.pesc(root) .. "/?", "")
			out[#out + 1] = {
				path = path,
				line = tonumber(lnum),
				col  = type(col) == "number" and col or (tonumber(col) or 1),
				text = text,
			}
			if #out >= MAX_RESULTS then break end
		end
	end
	return out
end

-- Kill any in-flight grep. Called on close so we don't leave an
-- orphan process running after the picker disappears.
local function cancel_pending()
	if s and s.proc then
		s.proc:kill(15)  -- SIGTERM
		s.proc = nil
	end
end

-- ── Rendering ───────────────────────────────────────────────────
-- Find every literal occurrence of `query` in `text`, returning byte
-- ranges as { start_col, end_col } pairs (extmark coords: 0-indexed
-- start, exclusive 0-indexed end). Smart-case matches rg's behavior:
-- if the query has any uppercase, comparison is case-sensitive; else
-- lowered on both sides.
--
-- Limitation: rg interprets queries as regex by default, but we only
-- highlight literal substrings. A query like `fo+` will return rg
-- matches (a file containing "foo") but won't highlight anything in
-- the result line. The path/line still color correctly — only the
-- in-line match highlight is missing for regex queries.
local function find_matches(text, query)
	local out = {}
	if query == "" then return out end
	local case_sensitive = query:match("%u") ~= nil
	local hay    = case_sensitive and text  or text:lower()
	local needle = case_sensitive and query or query:lower()
	local i = 1
	while true do
		local s_pos, e_pos = hay:find(needle, i, true)  -- true = plain (no regex)
		if not s_pos then break end
		out[#out + 1] = { s_pos - 1, e_pos }            -- to extmark coords
		i = e_pos + 1
	end
	return out
end

local function render()
	if not s or not api.nvim_buf_is_valid(s.list_buf) then return end

	local lines = {}
	for i, r in ipairs(s.results) do
		-- Format: <path>:<line>  <text>. Path first so you can scan
		-- relevance, matched line follows for context.
		lines[i] = string.format("  %s:%d  %s", r.path, r.line, r.text)
	end
	if #lines == 0 then
		if s.searching then
			lines = { "  searching..." }
		elseif s.last_query == "" then
			lines = { "  (type a query and press <CR>)" }
		else
			lines = { "  (no matches)" }
		end
	end

	api.nvim_buf_set_lines(s.list_buf, 0, -1, false, lines)
	api.nvim_buf_clear_namespace(s.list_buf, ns, 0, -1)

	-- Per-result fg highlights: path → blue, separators → dim, line
	-- number → orange, matched text → pink/bold. All ranges are byte
	-- offsets into the rendered line — see the format above to follow
	-- the math (2-char indent + path + ':' + lnum_str + 2 spaces + text).
	for i, r in ipairs(s.results) do
		local row        = i - 1
		local indent     = 2
		local path_end   = indent + #r.path
		local lnum_str   = tostring(r.line)
		local lnum_start = path_end + 1                  -- after the ':'
		local lnum_end   = lnum_start + #lnum_str
		local text_start = lnum_end + 2                  -- skip the "  "

		api.nvim_buf_set_extmark(s.list_buf, ns, row, indent, {
			end_col = path_end, hl_group = "Directory",
		})
		api.nvim_buf_set_extmark(s.list_buf, ns, row, path_end, {
			end_col = path_end + 1, hl_group = "Comment",  -- the ':'
		})
		api.nvim_buf_set_extmark(s.list_buf, ns, row, lnum_start, {
			end_col = lnum_end, hl_group = "Number",
		})

		-- Highlight every literal occurrence of the query in the matched
		-- line. Reuses YravimFuzzyMatch (defined in our colorscheme) — both
		-- pickers want the same "this is what matched" visual.
		for _, span in ipairs(find_matches(r.text, s.last_query)) do
			api.nvim_buf_set_extmark(s.list_buf, ns, row, text_start + span[1], {
				end_col  = text_start + span[2],
				hl_group = "YravimFuzzyMatch",
			})
		end
	end

	-- Selected-row line bg drawn last. line_hl_group only affects bg, so
	-- the fg-only marks above compose cleanly underneath.
	if s.cursor <= #s.results then
		api.nvim_buf_set_extmark(s.list_buf, ns, s.cursor - 1, 0, {
			line_hl_group = "PmenuSel",
		})
	end

	if api.nvim_win_is_valid(s.list_win) and s.cursor <= #s.results then
		api.nvim_win_set_cursor(s.list_win, { s.cursor, 0 })
	end
end

-- ── The actual search ───────────────────────────────────────────
local function run_search(query)
	if not s then return end
	cancel_pending()

	if query == "" then
		s.results = {}
		s.cursor = 1
		render()
		return
	end

	s.searching = true
	render()

	local tool = s.tool
	local root = s.root

	s.proc = vim.system(
		build_cmd(tool, query, root),
		{ text = true },
		-- vim.schedule_wrap defers this to the main loop so we can safely
		-- call vim API functions (forbidden from libuv callback context).
		vim.schedule_wrap(function(out)
			if not s then return end  -- picker closed mid-search
			s.proc = nil
			s.searching = false

			-- A SIGTERM kill (close-while-running) surfaces here too.
			if out.signal and out.signal ~= 0 then return end
			-- Exit codes: 0 = matches, 1 = no matches (fine), 2+ = error.
			if out.code ~= 0 and out.code ~= 1 then
				s.results = {}
				render()
				return
			end

			s.results = parse_output(tool, out.stdout, root)
			s.cursor = 1
			render()
		end)
	)
end

local function move(delta)
	if not s or #s.results == 0 then return end
	s.cursor = math.max(1, math.min(#s.results, s.cursor + delta))
	render()
end

-- ── Closing ─────────────────────────────────────────────────────
function M.close()
	if not s then return end
	-- Leave insert mode before tearing down. Without this, the editor
	-- stays in the insert mode that startinsert put us in for the prompt,
	-- and the file we open inherits it.
	vim.cmd("stopinsert")
	cancel_pending()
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

-- ── Open the selected match ─────────────────────────────────────
local function open_selected(cmd)
	if not s then return end
	local pick = s.results[s.cursor]
	if not pick then return end

	local src_win = s.src_win
	local full = s.root .. "/" .. pick.path
	M.close()

	if api.nvim_win_is_valid(src_win) then
		api.nvim_set_current_win(src_win)
	end
	vim.cmd((cmd or "edit") .. " " .. vim.fn.fnameescape(full))
	-- nvim_win_set_cursor takes 1-based row + 0-based col, so we shift col.
	pcall(api.nvim_win_set_cursor, 0, { pick.line, math.max(0, pick.col - 1) })
	vim.cmd("normal! zz")  -- vertically center the matched line
end

-- ── <CR> / <S-CR> handler — search OR open ─────────────────────
-- If the prompt's text differs from the last search, run a fresh search.
-- Otherwise (query unchanged), open the selected result with `open_cmd`.
-- This way Enter is "do the obvious next thing" — search after typing,
-- open after navigating. Two bindings just differ in HOW the file opens
-- when the open branch is taken: <CR> = edit, <S-CR> = vsplit.
local function on_enter(open_cmd)
	if not s then return end
	local q = api.nvim_buf_get_lines(s.prompt_buf, 0, 1, false)[1] or ""
	if q ~= s.last_query then
		s.last_query = q
		run_search(q)
	else
		open_selected(open_cmd)
	end
end

-- ── Open the picker ─────────────────────────────────────────────
function M.open()
	if s then M.close(); return end

	local tool = backend()
	if tool == "grep" then
		vim.notify("livegrep: rg not found, falling back to grep (slower)",
			vim.log.levels.INFO)
	end

	local W = math.floor(vim.o.columns * 0.8)
	local H = math.floor(vim.o.lines   * 0.6)
	local R = math.floor((vim.o.lines   - H) / 2)
	local C = math.floor((vim.o.columns - W) / 2)

	s = {
		src_win    = api.nvim_get_current_win(),
		root       = vim.fn.getcwd(),
		tool       = tool,
		results    = {},
		cursor     = 1,
		last_query = "",
		searching  = false,
	}

	s.prompt_buf = api.nvim_create_buf(false, true)
	s.prompt_win = api.nvim_open_win(s.prompt_buf, true, {
		relative  = "editor",
		row       = R, col = C,
		width     = W, height = 1,
		border    = "rounded",
		title     = string.format(" grep · %s · %s ", tool, vim.fn.fnamemodify(s.root, ":~")),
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
	-- Long matched lines should stay on a single row — one result per
	-- visible row keeps navigation consistent. `style = "minimal"` doesn't
	-- guarantee wrap=off, so we set it explicitly.
	vim.wo[s.list_win].wrap = false

	render()

	local opts = { buffer = s.prompt_buf, nowait = true, silent = true }
	local both = { "i", "n" }
	vim.keymap.set(both, "<Esc>",  M.close, opts)
	vim.keymap.set("n",  "q",      M.close, opts)
	-- <CR> dual-purpose: searches when the query is new, opens otherwise.
	-- <CR> opens in the current window; <S-CR> opens in a vertical split.
	-- <C-x>/<C-v> are explicit split forms (and skip the search-on-changed
	-- behavior — they always open the selected result).
	vim.keymap.set(both, "<CR>",    function() on_enter("edit")        end, opts)
	vim.keymap.set(both, "<S-CR>",  function() on_enter("vsplit")      end, opts)
	vim.keymap.set(both, "<C-x>",   function() open_selected("split")  end, opts)
	vim.keymap.set(both, "<C-v>",   function() open_selected("vsplit") end, opts)
	vim.keymap.set(both, "<C-j>",  function() move(1)                 end, opts)
	vim.keymap.set(both, "<C-k>",  function() move(-1)                end, opts)
	vim.keymap.set(both, "<Down>", function() move(1)                 end, opts)
	vim.keymap.set(both, "<Up>",   function() move(-1)                end, opts)

	vim.cmd("startinsert")
end

return M
