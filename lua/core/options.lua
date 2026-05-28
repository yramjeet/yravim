-- vim.opt is the Lua interface to set/get/append vim options.
-- Equivalent to `:set` in vimscript. See `:h vim.opt`.
local opt = vim.opt

-- ── Line numbers ────────────────────────────────────────────────
opt.number = true             -- show absolute line number on the current line
opt.relativenumber = true     -- show relative numbers on other lines (so `5j` jumps 5 down)
opt.signcolumn = "yes"        -- always render the sign column so text doesn't shift when LSP/git signs appear
opt.cursorline = true         -- highlight the line the cursor is on
opt.scrolloff = 8             -- keep 8 lines visible above/below the cursor when scrolling
opt.sidescrolloff = 8         -- same, but horizontal
opt.wrap = false              -- don't visually wrap long lines; let them extend off-screen

-- ── Indentation ─────────────────────────────────────────────────
opt.expandtab = false         -- pressing <Tab> inserts a real tab character (not spaces)
opt.tabstop = 4               -- how many columns a <Tab> is rendered as (display only)
opt.shiftwidth = 0            -- 0 means "use tabstop"; one knob to rule indent width
opt.softtabstop = 0           -- 0 means "use tabstop"; <Tab>/<BS> behave consistently
opt.smartindent = true        -- auto-indent new lines based on syntax (C-like rules)

-- ── Search ──────────────────────────────────────────────────────
opt.ignorecase = true         -- case-insensitive search by default
opt.smartcase = true          -- ...but become case-sensitive if the pattern has any uppercase
opt.incsearch = true          -- show partial matches as you type the search pattern
opt.hlsearch = true           -- highlight all matches after pressing <Enter>

-- ── Window splits ───────────────────────────────────────────────
opt.splitright = true         -- :vsplit opens the new window to the right (not the left)
opt.splitbelow = true         -- :split opens the new window below (not above)

-- ── Files & undo ────────────────────────────────────────────────
opt.undofile = true           -- persist undo history to disk so it survives closing the file
opt.swapfile = false          -- disable the .swp file; we rely on undofile + git instead
opt.backup = false            -- don't write backup files before overwriting

-- ── Appearance ──────────────────────────────────────────────────
opt.termguicolors = true      -- enable 24-bit RGB colors (required by most modern colorschemes)
opt.background = "dark"       -- tell colorschemes to prefer their dark variant

-- ── Responsiveness ──────────────────────────────────────────────
opt.updatetime = 250          -- ms of idle before CursorHold fires & swap is written (LSP hover, gitsigns)
opt.timeoutlen = 550          -- ms to wait for the next key in a mapping sequence (e.g. `<leader>ff`)

-- ── Completion & misc ───────────────────────────────────────────
opt.completeopt = { "menu", "menuone", "noselect", "popup", "fuzzy" }
                              -- menu: show popup; menuone: even with one match;
                              -- noselect: nothing pre-selected (typing keeps filtering);
                              -- popup: side panel with the selected item's docs;
                              -- fuzzy: forgiving matching (since nvim 0.11)
opt.pumheight = 12            -- cap popup at 12 rows so it doesn't dominate the screen
opt.shortmess:append("c")     -- mute "Pattern not found" / completion-progress chatter in cmdline
opt.clipboard = "unnamedplus" -- yank/paste use the system clipboard (+ register) by default
opt.mouse = "a"               -- enable mouse in all modes (resize splits, click to position cursor)

-- ── Whitespace visualization ────────────────────────────────────
opt.list = true               -- render special characters listed below
opt.listchars = { tab = "» ", trail = "·", nbsp = "␣" }
                              -- tabs as `» `, trailing spaces as `·`, non-breaking spaces as `␣`
