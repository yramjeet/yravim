-- Prepend per-language tool dirs to nvim's own PATH so spawned LSP
-- servers and external commands are findable even when the launching
-- shell didn't add them. Contained to nvim — does not affect $PATH in
-- terminals or other apps. Add a dir here if you install a tool whose
-- bin lives outside the standard locations.
for _, dir in ipairs({ "~/go/bin", "~/.bun/bin", "~/.cargo/bin" }) do
	local expanded = vim.fn.expand(dir)
	if vim.fn.isdirectory(expanded) == 1 and not vim.env.PATH:find(expanded, 1, true) then
		vim.env.PATH = expanded .. ":" .. vim.env.PATH
	end
end

-- Set leader BEFORE loading anything that defines `<leader>` mappings,
-- otherwise those mappings bind to whatever the leader was at load time.
vim.g.mapleader = " "
vim.g.maplocalleader = " "

-- Bundled ftplugins (lua.lua, vim.lua, markdown.lua, query.lua, ...) call
-- `vim.treesitter.start()` unconditionally. This nvim build ships no
-- parsers, so every such file open throws "Parser could not be created".
-- Wrap the function so missing parsers fail silently — when we install
-- a plugin manager and pull `nvim-treesitter` (or drop `.so` parsers in
-- runtime/parser/), this wrapper becomes a no-op.
local _ts_start = vim.treesitter.start
vim.treesitter.start = function(...)
	pcall(_ts_start, ...)
end

require("core.options")
require("core.keymaps")
require("core.autocmds")
require("core.completion").setup()

-- Apply our colorscheme. Must come after `termguicolors = true` (set in
-- options.lua) — otherwise hex colors fall back to a 16-color palette.
vim.cmd.colorscheme("yravim")

-- LSP comes last so it can reference theme highlight groups (Diagnostic*,
-- etc.) without race-y reload behavior. Servers are gated by executable
-- presence, so missing tooling silently skips.
require("lsp")
