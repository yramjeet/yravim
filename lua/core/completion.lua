-- Hybrid auto-completion engine that merges LSP suggestions with a
-- buffer-keyword scan. Built because vim.lsp.completion's autotrigger
-- has two weaknesses:
--
--   1. Same-file symbols sometimes don't show up. ts_ls in particular
--      omits local functions/variables depending on project mode and
--      indexer state. Our buffer scan guarantees they're in the popup.
--
--   2. The popup vanishes on backspace. Our TextChangedI handler
--      re-fires on every text change (typing AND backspacing), so the
--      popup persists through corrections.
--
-- One unified engine: we drive vim.fn.complete() ourselves and the
-- built-in autotrigger is disabled (in lsp/init.lua).

local M = {}
local api = vim.api

-- ── Word-context helpers ────────────────────────────────────────
-- Find the identifier currently being typed. Returns the prefix string
-- AND its starting column (1-indexed, matching vim.fn.complete's contract).
local function word_prefix()
	local col = vim.fn.col(".") - 1
	if col == 0 then return "", vim.fn.col(".") end
	local line = api.nvim_get_current_line():sub(1, col)
	local start_idx = line:find("[%w_]+$")
	if not start_idx then return "", vim.fn.col(".") end
	return line:sub(start_idx), start_idx
end

-- ── Matching ────────────────────────────────────────────────────
-- Subsequence match: every character of `query` appears in `candidate`
-- in order (not necessarily consecutively). `helW` matches `helloWorld`
-- and `helperWidget`; `xyz` matches nothing without those chars in
-- order.
--
-- Smart-case: query has any uppercase → case-sensitive; else fold both
-- sides to lowercase. So `Wor` matches `helloWorld` but not the
-- lowercase `world`, while `wor` matches both.
local function subseq_match(query, candidate)
	if #query == 0 then return true end
	local case_sensitive = query:match("%u") ~= nil
	local q = case_sensitive and query     or query:lower()
	local c = case_sensitive and candidate or candidate:lower()
	local qi = 1
	for ci = 1, #c do
		if c:sub(ci, ci) == q:sub(qi, qi) then
			qi = qi + 1
			if qi > #q then return true end
		end
	end
	return false
end

-- ── Buffer-keyword scan ─────────────────────────────────────────
-- Walk every loaded "normal" buffer (skipping help/terminal/etc.) and
-- collect identifiers that subsequence-match `prefix`. Same-file
-- symbols dominate naturally because the current buffer is usually
-- the source of most relevant identifiers.
local function buffer_keywords(prefix, exclude)
	local out, seen = {}, {}
	if exclude and exclude ~= "" then seen[exclude] = true end
	for _, buf in ipairs(api.nvim_list_bufs()) do
		if api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then
			local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
			for _, line in ipairs(lines) do
				for w in line:gmatch("[%w_][%w_]+") do
					if not seen[w] and #w > #prefix and subseq_match(prefix, w) then
						seen[w] = true
						out[#out + 1] = { word = w, menu = "[buf]" }
					end
				end
			end
		end
	end
	return out
end

-- ── LSP request ─────────────────────────────────────────────────
-- Fan out textDocument/completion to every attached client that
-- supports it, then invoke cb(items) once when all have responded.
-- Each item is normalized to vim.fn.complete's dict shape.
local function lsp_items(cb)
	local clients = {}
	for _, c in ipairs(vim.lsp.get_clients({ bufnr = 0 })) do
		if c:supports_method("textDocument/completion") then
			clients[#clients + 1] = c
		end
	end
	if #clients == 0 then cb({}); return end

	local pending = #clients
	local items   = {}
	for _, c in ipairs(clients) do
		local params = vim.lsp.util.make_position_params(0, c.offset_encoding)
		c:request("textDocument/completion", params, function(err, result)
			pending = pending - 1
			if not err and result then
				-- The LSP spec returns either CompletionList ({items=[...]})
				-- or a plain array; normalize.
				local list = (type(result) == "table" and result.items) or result
				for _, item in ipairs(list or {}) do
					-- insertTextFormat == 2 means snippet syntax ($1, ${1:x}).
					-- We can't expand those without snippet support — fall back
					-- to the visible label so we don't insert raw $1 placeholders.
					local word
					if item.insertTextFormat == 2 then
						word = item.label
					else
						word = item.insertText or item.label
					end
					items[#items + 1] = {
						word = word,
						abbr = item.label,
						menu = "[lsp]",
						info = item.detail or "",
					}
				end
			end
			if pending == 0 then cb(items) end
		end, 0)
	end
end

-- ── Trigger ─────────────────────────────────────────────────────
-- Two anti-thrash mechanisms work together:
--
--   1. DEBOUNCE: TextChangedI fires per-keystroke. Without debouncing,
--      typing "hello" sends 5 LSP requests; whichever responds first
--      opens a popup, later responses each call vim.fn.complete() again,
--      which destroys and rebuilds the popup — the visible re-render.
--      With ~75ms of idle required, rapid typing collapses to one
--      request after you pause.
--
--   2. DON'T-REPLACE-IF-VISIBLE: a late response arriving while a popup
--      is already open shouldn't blow it away. Vim's built-in
--      auto-filtering (TextChangedP) narrows the existing popup as you
--      keep typing — that's the smooth experience we want.

local DEBOUNCE_MS = 75

local timer = nil       -- libuv timer for debouncing
local triggering = false  -- re-entry guard around vim.fn.complete()

local function do_trigger()
	if triggering then return end
	if vim.fn.pumvisible() == 1 then return end  -- popup up, let Vim filter
	if vim.fn.mode() ~= "i" then return end
	-- Skip prompt/scratch/terminal/quickfix buffers — completion in the
	-- explorer / fuzzyfinder / livegrep prompts is just noise. Normal
	-- file buffers have buftype == "".
	if vim.bo.buftype ~= "" then return end

	local prefix, start_col = word_prefix()
	if #prefix == 0 then return end

	local kw = buffer_keywords(prefix, prefix)

	lsp_items(function(lsp)
		if vim.fn.mode() ~= "i" then return end
		-- Stale response: prefix moved on while we waited.
		local current = word_prefix()
		if current ~= prefix then return end
		-- Popup opened from an earlier response (or our own buffer-only
		-- fallback). Vim is filtering it; don't blow it away.
		if vim.fn.pumvisible() == 1 then return end

		-- Merge: LSP items first (richer metadata), then buffer keywords
		-- for anything LSP missed. Both passes apply the same subseq
		-- filter — keeps the popup tight and predictable regardless of
		-- which side a candidate came from. Dedup by inserted word.
		local seen, merged = {}, {}
		for _, it in ipairs(lsp) do
			if not seen[it.word] and it.word ~= prefix
			   and subseq_match(prefix, it.word) then
				seen[it.word] = true
				merged[#merged + 1] = it
			end
		end
		for _, it in ipairs(kw) do
			if not seen[it.word] then
				seen[it.word] = true
				merged[#merged + 1] = it
			end
		end
		-- Empty merged list → no popup. Vim's complete() with empty list
		-- silently no-ops, so we just return.
		if #merged == 0 then return end

		triggering = true
		vim.fn.complete(start_col, merged)
		vim.schedule(function() triggering = false end)
	end)
end

-- Schedule do_trigger() after DEBOUNCE_MS of idle. A new keystroke
-- before the timer fires resets it, so rapid typing collapses into one
-- trigger after you pause.
local function trigger()
	if timer then
		timer:stop()
		if not timer:is_closing() then timer:close() end
	end
	timer = vim.uv.new_timer()
	timer:start(DEBOUNCE_MS, 0, vim.schedule_wrap(function()
		if timer and not timer:is_closing() then timer:close() end
		timer = nil
		do_trigger()
	end))
end

function M.setup()
	api.nvim_create_autocmd("TextChangedI", {
		group    = api.nvim_create_augroup("yravim_completion", { clear = true }),
		callback = trigger,
	})
end

return M
