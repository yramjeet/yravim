-- Built-in LSP integration.
--
-- Uses Neovim 0.11's native vim.lsp.config / vim.lsp.enable APIs to
-- declaratively register language servers. No plugin manager, no
-- nvim-lspconfig — each server is a small explicit table below.
--
-- Servers are gated on `vim.fn.executable`, so a missing tool silently
-- no-ops instead of erroring every time you open the corresponding
-- filetype. Run `:LspStatus` to see what's configured vs. attached.

-- ── Diagnostic display ──────────────────────────────────────────
-- Configured once on module load. Our colorscheme defines all the
-- DiagnosticError/Warn/Info/Hint highlight groups, so these surfaces
-- pick up theme colors automatically.
vim.diagnostic.config({
	virtual_text = {            -- inline messages on the same line as the issue
		prefix  = "●",
		spacing = 4,
	},
	signs = {                   -- gutter markers in the sign column
		text = {
			[vim.diagnostic.severity.ERROR] = "E",
			[vim.diagnostic.severity.WARN]  = "W",
			[vim.diagnostic.severity.INFO]  = "I",
			[vim.diagnostic.severity.HINT]  = "H",
		},
	},
	severity_sort   = true,     -- show the worst severity per line first
	underline       = true,     -- undercurl beneath problematic ranges
	update_in_insert = false,   -- re-lint only after leaving insert mode (less flicker)
	float = { border = "rounded", source = true },
})

-- ── Server configurations ───────────────────────────────────────
-- Keys are names we choose; only used internally for vim.lsp.config /
-- vim.lsp.enable and in :LspStatus. The actual server selection is
-- driven by `cmd` (executable + args) and `filetypes`.
--
-- Install hints (macOS):
--   ts_ls          → npm install -g typescript-language-server typescript
--   gopls          → go install golang.org/x/tools/gopls@latest
--   rust_analyzer  → rustup component add rust-analyzer
--   pyright        → npm install -g pyright   (or pip install pyright)
--   clangd         → brew install llvm        (clangd ships with the toolchain)
--   html           → npm install -g vscode-langservers-extracted

local servers = {
	ts_ls = {
		cmd          = { "typescript-language-server", "--stdio" },
		filetypes    = { "javascript", "javascriptreact", "typescript", "typescriptreact" },
		root_markers = { "package.json", "tsconfig.json", "jsconfig.json", ".git" },
	},

	gopls = {
		cmd          = { "gopls" },
		filetypes    = { "go", "gomod", "gowork", "gotmpl" },
		root_markers = { "go.work", "go.mod", ".git" },
	},

	rust_analyzer = {
		cmd          = { "rust-analyzer" },
		filetypes    = { "rust" },
		root_markers = { "Cargo.toml", "Cargo.lock", ".git" },
	},

	pyright = {
		cmd          = { "pyright-langserver", "--stdio" },
		filetypes    = { "python" },
		root_markers = { "pyproject.toml", "setup.py", "pyrightconfig.json", ".git" },
	},

	clangd = {
		cmd          = { "clangd" },
		filetypes    = { "c", "cpp", "objc", "objcpp", "cuda" },
		root_markers = { "compile_commands.json", "compile_flags.txt", ".clangd", ".git" },
	},

	html = {
		cmd          = { "vscode-html-language-server", "--stdio" },
		filetypes    = { "html", "htmldjango" },
		root_markers = { "package.json", ".git" },
	},
}

-- ── Register & enable ───────────────────────────────────────────
-- vim.lsp.config(name, spec) just records the spec. vim.lsp.enable(names)
-- installs the autocmd that actually starts a server when a matching
-- filetype is opened. We split these so we can filter by executable
-- presence in between — only enable what's installed.
local to_enable = {}
for name, spec in pairs(servers) do
	if vim.fn.executable(spec.cmd[1]) == 1 then
		vim.lsp.config(name, spec)
		to_enable[#to_enable + 1] = name
	end
end
if #to_enable > 0 then
	vim.lsp.enable(to_enable)
end

-- ── On-attach: buffer-local keymaps ─────────────────────────────
-- Fires once per (buffer, client) pair. Mappings are buffer-scoped so
-- non-LSP buffers don't shadow vim's built-in `gd`, `gr`, etc.
vim.api.nvim_create_autocmd("LspAttach", {
	group = vim.api.nvim_create_augroup("yravim_lsp_attach", { clear = true }),
	callback = function(args)
		local buf = args.buf
		local client = vim.lsp.get_client_by_id(args.data.client_id)

		-- LSP completion is registered (omnifunc + manual <C-x><C-o>),
		-- but autotrigger is OFF — our own engine in lua/core/completion.lua
		-- drives the popup so it can merge LSP results with buffer keywords
		-- and re-fire on backspace. Two autotriggers would race.
		if client and client:supports_method("textDocument/completion") then
			vim.lsp.completion.enable(true, client.id, buf, { autotrigger = false })
		end

		local function map(lhs, rhs, desc)
			vim.keymap.set("n", lhs, rhs, { buffer = buf, desc = desc, silent = true })
		end

		map("gd",         vim.lsp.buf.definition,     "LSP: go to definition")
		map("gD",         vim.lsp.buf.declaration,    "LSP: go to declaration")
		map("gi",         vim.lsp.buf.implementation, "LSP: go to implementation")
		map("gr",         vim.lsp.buf.references,     "LSP: find references")
		map("K",          vim.lsp.buf.hover,          "LSP: hover docs")
		map("<leader>rn", vim.lsp.buf.rename,         "LSP: rename symbol")
		map("<leader>ca", vim.lsp.buf.code_action,    "LSP: code action")
		map("<leader>F",  function() vim.lsp.buf.format({ async = true }) end,
		                                              "LSP: format buffer")
	end,
})

-- ── :LspStatus ──────────────────────────────────────────────────
-- Quick sanity check: which servers are registered, which executables
-- are missing, and which clients are attached to the current buffer.
vim.api.nvim_create_user_command("LspStatus", function()
	local lines = { "Configured servers:" }
	for name, spec in pairs(servers) do
		local present = vim.fn.executable(spec.cmd[1]) == 1
		lines[#lines + 1] = string.format("  [%s] %-15s (%s)",
			present and "ok" or "--", name, spec.cmd[1])
	end
	lines[#lines + 1] = ""
	lines[#lines + 1] = "Active clients on this buffer:"
	local clients = vim.lsp.get_clients({ bufnr = 0 })
	if #clients == 0 then
		lines[#lines + 1] = "  (none)"
	else
		for _, c in ipairs(clients) do
			lines[#lines + 1] = string.format("  • %s (id %d)", c.name, c.id)
		end
	end
	vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO, { title = "LSP" })
end, { desc = "Show LSP server status" })
