-- vim.keymap.set(mode, lhs, rhs, opts)
--   mode: "n" normal, "i" insert, "v" visual, "x" visual-only, "t" terminal, "" = n+v+o
--   opts.desc shows up in `:map` listings and which-key plugins
local map = vim.keymap.set

-- ── Quality of life ─────────────────────────────────────────────
-- Clear search highlight when you press <Esc> in normal mode.
map("n", "<Esc>", "<cmd>nohlsearch<CR>", { desc = "Clear search highlight" })

map("n", "<leader>w", "<cmd>write<CR>", { desc = "Save file" })

-- New buffer with a name chosen up front. `:edit` on a non-existent
-- path creates a new unsaved buffer already tied to that filename, so
-- filetype detection and LSP attach immediately, and <leader>w just
-- works. The prompt is pre-filled with cwd + "/" so you only type the
-- filename; <Tab> completes against existing paths.
--
-- If the parent directory doesn't exist, create it recursively before
-- opening the buffer. Without this, plain :write later would fail with
-- "Can't open file for writing" on any path containing a missing dir.
map("n", "<leader>n", function()
	local path = vim.fn.input("New file: ", vim.fn.getcwd() .. "/", "file")
	if path == "" then return end                 -- user aborted

	local dir = vim.fs.dirname(vim.fn.fnamemodify(path, ":p"))
	if vim.fn.isdirectory(dir) == 0 then
		-- "p" = parents, like `mkdir -p`. Quietly no-ops if the dir
		-- exists, errors only on permission issues — let those surface.
		vim.fn.mkdir(dir, "p")
	end

	vim.cmd("edit " .. vim.fn.fnameescape(path))
end, { desc = "New buffer (prompts for filename, mkdir -p)" })

map("n", "<leader>q", "<cmd>quit<CR>", { desc = "Quit window" })
map("n", "<leader>Q", "<cmd>qa!<CR>",  { desc = "Force quit all" })

-- Disable plain `Q`. Default = "replay last recorded macro", which errors
-- with E354 when no macro has been recorded yet. Easy to hit by accident
-- (e.g. <leader>Q where the Space-leader sequence timed out at 400ms).
-- We still get macro replay via `@@` (last) or `@a` (named register a).
map({ "n", "x" }, "Q", "<nop>", { desc = "Disabled (was: replay last macro)" })

-- ── Window navigation ───────────────────────────────────────────
-- Move between splits with Ctrl+h/j/k/l instead of the awkward <C-w>h etc.
map("n", "<C-h>", "<C-w>h", { desc = "Go to left window" })
map("n", "<C-j>", "<C-w>j", { desc = "Go to lower window" })
map("n", "<C-k>", "<C-w>k", { desc = "Go to upper window" })
map("n", "<C-l>", "<C-w>l", { desc = "Go to right window" })

-- Resize splits with arrow keys (otherwise unused in normal mode).
map("n", "<C-Up>",    "<cmd>resize +2<CR>",          { desc = "Increase height" })
map("n", "<C-Down>",  "<cmd>resize -2<CR>",          { desc = "Decrease height" })
map("n", "<C-Left>",  "<cmd>vertical resize -2<CR>", { desc = "Decrease width" })
map("n", "<C-Right>", "<cmd>vertical resize +2<CR>", { desc = "Increase width" })

-- ── Buffer navigation ───────────────────────────────────────────
map("n", "<S-h>", "<cmd>bprevious<CR>", { desc = "Previous buffer" })
map("n", "<S-l>", "<cmd>bnext<CR>",     { desc = "Next buffer" })
map("n", "<leader>bd", "<cmd>bdelete<CR>", { desc = "Delete buffer" })

-- ── Editing ─────────────────────────────────────────────────────
-- Keep cursor centered when jumping half a page or through search results.
map("n", "<C-d>", "<C-d>zz", { desc = "Half page down (centered)" })
map("n", "<C-u>", "<C-u>zz", { desc = "Half page up (centered)" })
map("n", "n",     "nzzzv",   { desc = "Next match (centered)" })
map("n", "N",     "Nzzzv",   { desc = "Prev match (centered)" })

-- Move highlighted lines up/down in visual mode (re-indents automatically).
map("v", "J", ":m '>+1<CR>gv=gv", { desc = "Move selection down" })
map("v", "K", ":m '<-2<CR>gv=gv", { desc = "Move selection up" })

-- Stay in visual mode after indenting so you can indent again.
map("v", "<", "<gv", { desc = "Indent left, keep selection" })
map("v", ">", ">gv", { desc = "Indent right, keep selection" })

-- Paste over selection without overwriting the unnamed register.
-- Default behavior: pasting in visual mode replaces your yanked text.
map("v", "p", '"_dP', { desc = "Paste without yanking the replaced text" })

-- ── Completion popup navigation (insert mode) ──────────────────
-- `expr = true` lets the keymap return a keystroke string that gets
-- fed back into vim instead of executed as a command. This lets us
-- conditionally substitute keys based on whether the popup is open.
--
-- The pattern:
--   Tab    → next item if popup open, else literal Tab
--   S-Tab  → prev item if popup open, else literal S-Tab
--   CR     → accept selection ONLY if popup is open AND an item is
--            highlighted (i.e. user pressed Tab first); otherwise plain CR
--
-- With `completeopt` containing "noselect", nothing is auto-highlighted,
-- so CR keeps inserting newlines as normal — you only "interact with"
-- the popup when you press Tab. Avoids the classic "CR ate my newline"
-- frustration.
map("i", "<Tab>", function()
	return vim.fn.pumvisible() == 1 and "<C-n>" or "<Tab>"
end, { expr = true, desc = "Popup: next / literal Tab" })

map("i", "<S-Tab>", function()
	return vim.fn.pumvisible() == 1 and "<C-p>" or "<S-Tab>"
end, { expr = true, desc = "Popup: prev / literal S-Tab" })

map("i", "<CR>", function()
	if vim.fn.pumvisible() == 1 and vim.fn.complete_info({ "selected" }).selected ~= -1 then
		return "<C-y>"            -- <C-y> = "accept current popup item"
	end
	return "<CR>"
end, { expr = true, desc = "Popup: accept (if selected) / literal CR" })

-- ── Custom plugins ──────────────────────────────────────────────
-- File explorer: a floating-window picker over the current path. Lives
-- at lua/plugins/explorer.lua. Lazy-required so the plugin module isn't
-- loaded until the first invocation.
map("n", "<leader>e", function() require("plugins.explorer").open() end,
	{ desc = "Open file explorer" })
map("n", "<leader>f", function() require("plugins.fuzzyfinder").open() end,
	{ desc = "Fuzzy find files in project" })
map("n", "<leader>g", function() require("plugins.livegrep").open() end,
	{ desc = "Grep text in project" })

-- Toggle zoom: collapse to current window, restore on second press.
-- Implementation in lua/plugins/zoom.lua (snapshots layout tree, runs
-- :only, recreates splits on toggle).
map("n", "<leader>z", function() require("plugins.zoom").toggle() end,
	{ desc = "Toggle window zoom (fullscreen)" })

-- ── Diagnostics (LSP-adjacent, harmless without LSP) ────────────
map("n", "[d", function() vim.diagnostic.jump({ count = -1 }) end, { desc = "Prev diagnostic" })
map("n", "]d", function() vim.diagnostic.jump({ count =  1 }) end, { desc = "Next diagnostic" })
map("n", "<leader>d", vim.diagnostic.open_float, { desc = "Show line diagnostics" })
