-- Autocommands run code in response to editor events. Pattern:
--   vim.api.nvim_create_autocmd(event, { group = ..., pattern = ..., callback = ... })
-- Grouping autocmds is important: re-sourcing this file with `clear = true`
-- wipes the previous registration so we don't stack duplicates.
local augroup = function(name)
	return vim.api.nvim_create_augroup("yravim_" .. name, { clear = true })
end

-- ── Briefly highlight yanked text ───────────────────────────────
-- Visual feedback so you can see exactly what `y` / `yy` / `yiw` grabbed.
vim.api.nvim_create_autocmd("TextYankPost", {
	group = augroup("highlight_yank"),
	callback = function()
		vim.hl.on_yank({ timeout = 150 })
	end,
})

-- ── Restore last cursor position when reopening a file ──────────
-- Vim records the last position in the `"` mark; we jump to it on open,
-- skipping commit messages where you almost always want to start at line 1.
vim.api.nvim_create_autocmd("BufReadPost", {
	group = augroup("last_loc"),
	callback = function(args)
		local mark = vim.api.nvim_buf_get_mark(args.buf, '"')
		local line_count = vim.api.nvim_buf_line_count(args.buf)
		if mark[1] > 0 and mark[1] <= line_count and vim.bo[args.buf].filetype ~= "gitcommit" then
			pcall(vim.api.nvim_win_set_cursor, 0, mark)
		end
	end,
})

-- ── Auto-resize splits when the terminal window is resized ──────
-- Without this, splits keep their old proportions after you resize iTerm/tmux.
vim.api.nvim_create_autocmd("VimResized", {
	group = augroup("resize_splits"),
	command = "tabdo wincmd =",
})

-- ── Strip trailing whitespace on save ───────────────────────────
-- Saves the cursor position so you don't jump to the top of the file.
vim.api.nvim_create_autocmd("BufWritePre", {
	group = augroup("trim_whitespace"),
	callback = function()
		local view = vim.fn.winsaveview()
		vim.cmd([[keeppatterns %s/\s\+$//e]])
		vim.fn.winrestview(view)
	end,
})

-- ── Quick-close certain filetypes with `q` ──────────────────────
-- Help, man pages, quickfix, etc. should be dismissable like a popup.
vim.api.nvim_create_autocmd("FileType", {
	group = augroup("close_with_q"),
	pattern = { "help", "man", "qf", "checkhealth", "lspinfo", "notify" },
	callback = function(args)
		vim.bo[args.buf].buflisted = false
		vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = args.buf, silent = true })
	end,
})
