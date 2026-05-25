-- Toggle "zoom": collapse to just the current window, then on second
-- press recreate the original split topology and refocus.
--
-- Approach: snapshot vim.fn.winlayout() (which is a tree of "row"/"col"/
-- "leaf" nodes) plus the buffer + cursor view per leaf. To unzoom, walk
-- the saved tree and rebuild splits by issuing :vsplit / :split commands
-- in the right order, then drop each leaf's buffer back into its window.
--
-- Limitation: window SIZES aren't preserved — splits come back at vim's
-- default equal sizing. Restoring exact dimensions is fiddly because
-- it requires replaying sizes after the layout exists, in a particular
-- order. Acceptable for now; the topology is what matters.

local api = vim.api

local M = {}

-- Saved snapshot, nil when nothing is zoomed. Module-level so the
-- toggle persists across calls. (Global, not per-tab — zooming in one
-- tab and switching tabs while zoomed is an edge case we don't handle.)
local snapshot = nil

-- ── Snapshot ────────────────────────────────────────────────────
-- Walk winlayout() into our own structure:
--   leaf  → { kind = "leaf", buf, view, focus }
--   split → { kind = "row"|"col", children = [...] }
local function take_snapshot()
	local cur_winid = api.nvim_get_current_win()
	local function walk(node)
		if node[1] == "leaf" then
			local winid = node[2]
			return {
				kind  = "leaf",
				buf   = api.nvim_win_get_buf(winid),
				-- nvim_win_call switches to winid for the duration of fn,
				-- letting us call winsaveview against the right window.
				view  = api.nvim_win_call(winid, vim.fn.winsaveview),
				focus = winid == cur_winid,
			}
		end
		local kids = {}
		for _, child in ipairs(node[2]) do
			kids[#kids + 1] = walk(child)
		end
		return { kind = node[1], children = kids }
	end
	return walk(vim.fn.winlayout())
end

-- ── Restore ─────────────────────────────────────────────────────
-- Starting from a single window (we ran :only first), recursively
-- recreate splits to match the snapshot. Strategy per non-leaf node:
--   1. Create N-1 splits adjacent to the current window so we have
--      N siblings in a row (vsplit) or column (split).
--   2. Walk left-to-right / top-to-bottom, recursing into each.
-- Vim's `rightbelow` modifier puts the new pane to the right (vsplit)
-- or below (split) of current — predictable ordering.
local function restore(tree)
	local focus_win = nil

	local function visit(node)
		if node.kind == "leaf" then
			if node.buf and api.nvim_buf_is_valid(node.buf) then
				api.nvim_win_set_buf(0, node.buf)
				if node.view then
					api.nvim_win_call(0, function() vim.fn.winrestview(node.view) end)
				end
			end
			if node.focus then
				focus_win = api.nvim_get_current_win()
			end
			return
		end

		local kids = node.children
		local n = #kids
		if n == 0 then return end

		-- Step 1: build the row/col of N adjacent windows up front, then
		-- fill each with its child subtree. Doing it in this order avoids
		-- "where's the anchor for the next split?" tracking after deep
		-- recursion has moved focus around.
		local wins = { api.nvim_get_current_win() }
		for _ = 2, n do
			if node.kind == "row" then
				vim.cmd("rightbelow vsplit")
			else
				vim.cmd("rightbelow split")
			end
			wins[#wins + 1] = api.nvim_get_current_win()
		end

		-- Step 2: fill each slot.
		for i, win in ipairs(wins) do
			api.nvim_set_current_win(win)
			visit(kids[i])
		end
	end

	visit(tree)

	if focus_win and api.nvim_win_is_valid(focus_win) then
		api.nvim_set_current_win(focus_win)
	end
end

-- ── Toggle ──────────────────────────────────────────────────────
function M.toggle()
	if snapshot then
		-- Currently zoomed → restore the original layout. Wipe to a
		-- clean single-window state first, in case the user opened
		-- extra splits while zoomed (those get discarded).
		local saved = snapshot
		snapshot = nil
		pcall(vim.cmd, "only")
		restore(saved)
	else
		-- Not zoomed → capture the layout, then collapse to current.
		if #api.nvim_tabpage_list_wins(0) <= 1 then
			vim.notify("zoom: only one window — nothing to zoom", vim.log.levels.INFO)
			return
		end
		snapshot = take_snapshot()
		vim.cmd("only")
	end
end

return M
